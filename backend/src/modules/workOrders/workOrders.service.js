import { prisma } from '../../db.js';
import { AppError, ConflictError, ForbiddenError, NotFoundError } from '../../errors.js';
import { paginated, toSkipTake } from '../../lib/pagination.js';
import { toDecimalString, toNumber } from '../../lib/quantity.js';
import { changeStock } from '../inventory/inventory.service.js';
import {
  CLOSED_STATUSES,
  DIAGNOSTICS_STATUSES,
  PARTS_STATUSES,
  HISTORY_ACTION,
  STATUS,
  TRANSITIONS,
  formatNumber,
} from './workOrders.rules.js';

const person = { select: { id: true, fullName: true } };

const summaryInclude = {
  client: { select: { id: true, name: true } },
  location: { select: { id: true, name: true, address: true } },
  equipment: { select: { id: true, name: true, type: true, serialNumber: true } },
  technician: person,
  createdBy: person,
};

const attachmentSelect = { id: true, workOrderId: true, mimeType: true, sizeBytes: true, createdAt: true, user: person };

const detailInclude = {
  ...summaryInclude,
  comments: { orderBy: { createdAt: 'asc' }, include: { user: person } },
  attachments: { orderBy: { createdAt: 'asc' }, select: attachmentSelect },
  parts: {
    orderBy: { createdAt: 'asc' },
    include: {
      sparePart: { select: { id: true, name: true, sku: true, unit: true, quantityOnHand: true } },
    },
  },
};

// Each part line shows the current stock, so the technician sees a shortage before completing.
function presentPartLine({ sparePartId, workOrderId, ...line }) {
  const quantity = toNumber(line.quantity);
  const onHand = toNumber(line.sparePart.quantityOnHand);
  return {
    ...line,
    quantity,
    sparePart: { ...line.sparePart, quantityOnHand: onHand },
    enoughStock: line.writtenOff || onHand >= quantity,
  };
}

export function present(workOrder) {
  const { number, clientId, locationId, equipmentId, technicianId, createdById, ...rest } = workOrder;
  const result = { ...rest, number: formatNumber(number) };
  if (workOrder.parts) {
    result.parts = workOrder.parts.map(presentPartLine);
  }
  return result;
}

function isOffice(user) {
  return user.role === 'ADMIN' || user.role === 'DISPATCHER';
}

// A technician only sees work orders assigned to them. For anyone else the order "does not exist".
function assertVisible(user, workOrder) {
  if (!workOrder || (!isOffice(user) && workOrder.technicianId !== user.id)) {
    throw new NotFoundError('Work order not found');
  }
}

function assertOpen(workOrder) {
  if (CLOSED_STATUSES.includes(workOrder.status)) {
    throw new ConflictError('WORK_ORDER_CLOSED', `Work order is ${workOrder.status} and cannot be changed`);
  }
}

async function versionConflict(tx, id) {
  const current = await tx.workOrder.findUnique({ where: { id }, include: detailInclude });
  return new ConflictError('VERSION_CONFLICT', 'Work order was changed by someone else', {
    current: present(current),
  });
}

// Loads the work order, runs the checks, then updates it only if the version is still the one
// the client started from. Every change bumps the version and writes a history record.
// `apply(workOrder)` runs inside the same transaction after the update, for related rows.
async function changeWorkOrder(tx, { id, user, version, check, data = {}, history, apply }) {
  const workOrder = await tx.workOrder.findUnique({ where: { id } });
  assertVisible(user, workOrder);
  assertOpen(workOrder);
  check?.(workOrder);
  if (workOrder.version !== version) {
    throw await versionConflict(tx, id);
  }

  const { count } = await tx.workOrder.updateMany({
    where: { id, version },
    data: { ...data, version: { increment: 1 } },
  });
  if (count !== 1) {
    throw await versionConflict(tx, id);
  }

  const extraChanges = apply ? await apply(workOrder) : undefined;

  await tx.workOrderHistory.create({
    data: {
      workOrderId: id,
      userId: user.id,
      action: history.action,
      fromStatus: workOrder.status,
      toStatus: data.status ?? workOrder.status,
      changes: extraChanges ?? history.changes ?? undefined,
    },
  });

  const updated = await tx.workOrder.findUnique({ where: { id }, include: detailInclude });
  return present(updated);
}

export async function listWorkOrders(user, query) {
  const where = {};
  if (query.status) where.status = { in: query.status };
  if (query.priority) where.priority = query.priority;
  if (query.clientId) where.clientId = query.clientId;
  if (query.equipmentId) where.equipmentId = query.equipmentId;
  if (query.updatedSince) where.updatedAt = { gt: query.updatedSince };
  if (query.technicianId) where.technicianId = query.technicianId;
  if (!isOffice(user)) where.technicianId = user.id;

  const [items, total] = await prisma.$transaction([
    prisma.workOrder.findMany({
      where,
      include: summaryInclude,
      orderBy: [{ [query.sort]: query.order }, { number: 'desc' }],
      ...toSkipTake(query),
    }),
    prisma.workOrder.count({ where }),
  ]);
  return paginated(items.map(present), total, query);
}

export async function getWorkOrder(user, id) {
  const workOrder = await prisma.workOrder.findUnique({ where: { id }, include: detailInclude });
  assertVisible(user, workOrder);
  return present(workOrder);
}

export async function getHistory(user, id) {
  const workOrder = await prisma.workOrder.findUnique({ where: { id } });
  assertVisible(user, workOrder);
  return prisma.workOrderHistory.findMany({
    where: { workOrderId: id },
    orderBy: { createdAt: 'asc' },
    include: { user: person },
  });
}

export async function createWorkOrder(tx, user, input) {
  const equipment = await tx.equipment.findUnique({
    where: { id: input.equipmentId },
    include: { location: true },
  });
  if (!equipment) {
    throw new NotFoundError('Equipment not found');
  }

  const created = await tx.workOrder.create({
    data: {
      equipmentId: equipment.id,
      locationId: equipment.locationId,
      clientId: equipment.location.clientId,
      problemDescription: input.problemDescription,
      faultCategory: input.faultCategory,
      priority: input.priority,
      dueAt: input.dueAt ?? null,
      createdById: user.id,
    },
  });
  await tx.workOrderHistory.create({
    data: { workOrderId: created.id, userId: user.id, action: 'CREATED', toStatus: STATUS.NEW },
  });

  const full = await tx.workOrder.findUnique({ where: { id: created.id }, include: detailInclude });
  return present(full);
}

export async function updateWorkOrder(tx, user, id, { version, ...changes }) {
  return changeWorkOrder(tx, {
    id,
    user,
    version,
    data: changes,
    history: { action: 'UPDATED', changes },
  });
}

function checkTransition(action, user) {
  const rule = TRANSITIONS[action];
  if (!rule.roles.includes(user.role)) {
    throw new ForbiddenError();
  }
  return (workOrder) => {
    if (rule.assignedOnly && workOrder.technicianId !== user.id) {
      throw new NotFoundError('Work order not found');
    }
    if (!rule.from.includes(workOrder.status)) {
      throw new ConflictError('INVALID_TRANSITION', `Cannot ${action} a work order in status ${workOrder.status}`, {
        action,
        status: workOrder.status,
      });
    }
  };
}

export async function assignTechnician(tx, user, id, { version, technicianId }) {
  const check = checkTransition('assign', user);
  const technician = await tx.user.findUnique({ where: { id: technicianId } });
  if (!technician || technician.role !== 'TECHNICIAN' || !technician.isActive) {
    throw new AppError(422, 'INVALID_TECHNICIAN', 'The user is not an active technician');
  }

  return changeWorkOrder(tx, {
    id,
    user,
    version,
    check,
    data: { status: STATUS.ASSIGNED, technicianId },
    history: { action: HISTORY_ACTION.assign, changes: { technicianId } },
  });
}

export async function changeStatus(tx, user, id, action, { version, reason }) {
  const check = checkTransition(action, user);
  return changeWorkOrder(tx, {
    id,
    user,
    version,
    check,
    data: { status: TRANSITIONS[action].to },
    history: { action: HISTORY_ACTION[action], changes: reason ? { reason } : undefined },
  });
}

export async function recordDiagnostics(tx, user, id, { version, text }) {
  if (user.role !== 'TECHNICIAN') {
    throw new ForbiddenError();
  }
  return changeWorkOrder(tx, {
    id,
    user,
    version,
    check: (workOrder) => {
      if (workOrder.technicianId !== user.id) {
        throw new NotFoundError('Work order not found');
      }
      if (!DIAGNOSTICS_STATUSES.includes(workOrder.status)) {
        throw new ConflictError('INVALID_STATUS', 'Diagnostics can be recorded only while the work is in progress', {
          status: workOrder.status,
        });
      }
    },
    data: { diagnosticsText: text },
    history: { action: 'DIAGNOSTICS_RECORDED' },
  });
}

// Comments are only added, never edited, so they do not use the version check.
export async function addComment(tx, user, id, { text }) {
  const workOrder = await tx.workOrder.findUnique({ where: { id } });
  assertVisible(user, workOrder);
  assertOpen(workOrder);

  const comment = await tx.workOrderComment.create({
    data: { workOrderId: id, userId: user.id, text },
    include: { user: person },
  });
  // Touching updatedAt lets clients that sync by updatedSince notice the new comment.
  await tx.workOrder.update({ where: { id }, data: { updatedAt: new Date() } });
  await tx.workOrderHistory.create({
    data: {
      workOrderId: id,
      userId: user.id,
      action: 'COMMENT_ADDED',
      fromStatus: workOrder.status,
      toStatus: workOrder.status,
    },
  });
  return comment;
}

// Photos are only added, like comments, so they do not use the version check either.
// `save(attachment)` writes the file inside the same transaction: if writing fails, no record is left.
export async function addAttachment(tx, user, id, { mimeType, sizeBytes, extension }, save) {
  const workOrder = await tx.workOrder.findUnique({ where: { id } });
  assertVisible(user, workOrder);
  assertOpen(workOrder);

  const attachmentId = crypto.randomUUID();
  const fileName = `${attachmentId}.${extension}`;
  await save(fileName);

  const attachment = await tx.attachment.create({
    data: { id: attachmentId, workOrderId: id, userId: user.id, filePath: fileName, mimeType, sizeBytes },
    select: attachmentSelect,
  });
  await tx.workOrder.update({ where: { id }, data: { updatedAt: new Date() } });
  await tx.workOrderHistory.create({
    data: {
      workOrderId: id,
      userId: user.id,
      action: 'PHOTO_ADDED',
      fromStatus: workOrder.status,
      toStatus: workOrder.status,
      changes: { attachmentId },
    },
  });
  return attachment;
}

// Anyone who can see the work order can see its photos.
export async function getAttachment(user, attachmentId) {
  const attachment = await prisma.attachment.findUnique({
    where: { id: attachmentId },
    include: { workOrder: { select: { technicianId: true } } },
  });
  if (!attachment) {
    throw new NotFoundError('Attachment not found');
  }
  try {
    assertVisible(user, attachment.workOrder);
  } catch {
    throw new NotFoundError('Attachment not found');
  }
  return attachment;
}

function assignedTechnicianIn(user, statuses, message) {
  if (user.role !== 'TECHNICIAN') {
    throw new ForbiddenError();
  }
  return (workOrder) => {
    if (workOrder.technicianId !== user.id) {
      throw new NotFoundError('Work order not found');
    }
    if (!statuses.includes(workOrder.status)) {
      throw new ConflictError('INVALID_STATUS', message, { status: workOrder.status });
    }
  };
}

// Sets the used quantity of one spare part. Adding the same part again replaces the quantity.
// Stock is not touched here: parts are written off only when the work order is completed.
export async function setPart(tx, user, id, { version, sparePartId, quantity }) {
  const check = assignedTechnicianIn(user, PARTS_STATUSES, 'Parts can be recorded only while the work is in progress');
  const part = await tx.sparePart.findUnique({ where: { id: sparePartId } });
  if (!part) {
    throw new NotFoundError('Spare part not found');
  }

  return changeWorkOrder(tx, {
    id,
    user,
    version,
    check,
    history: { action: 'PART_SET' },
    apply: async () => {
      await tx.workOrderPart.upsert({
        where: { workOrderId_sparePartId: { workOrderId: id, sparePartId } },
        create: { workOrderId: id, sparePartId, quantity: toDecimalString(quantity) },
        update: { quantity: toDecimalString(quantity) },
      });
      return { sparePartId, sku: part.sku, quantity };
    },
  });
}

export async function removePart(tx, user, id, { version, lineId }) {
  const check = assignedTechnicianIn(user, PARTS_STATUSES, 'Parts can be changed only while the work is in progress');
  return changeWorkOrder(tx, {
    id,
    user,
    version,
    check,
    history: { action: 'PART_REMOVED' },
    apply: async () => {
      const line = await tx.workOrderPart.findFirst({ where: { id: lineId, workOrderId: id } });
      if (!line) {
        throw new NotFoundError('Part line not found');
      }
      await tx.workOrderPart.delete({ where: { id: lineId } });
      return { sparePartId: line.sparePartId, quantity: toNumber(line.quantity) };
    },
  });
}

// Completes the work order and writes off every recorded part in one transaction.
// If any part is short, the whole operation is rolled back: status, stock and history stay as they were.
export async function completeWorkOrder(tx, user, id, { version, workPerformed, laborMinutes }) {
  const check = assignedTechnicianIn(user, [STATUS.IN_PROGRESS], 'Only a work order in progress can be completed');

  return changeWorkOrder(tx, {
    id,
    user,
    version,
    check,
    data: { status: STATUS.COMPLETED, workPerformed, laborMinutes, completedAt: new Date() },
    history: { action: 'COMPLETED' },
    apply: async () => {
      // A fixed order of updates keeps two parallel completions from locking each other.
      const lines = await tx.workOrderPart.findMany({
        where: { workOrderId: id },
        orderBy: { sparePartId: 'asc' },
        include: { sparePart: true },
      });

      const shortages = [];
      for (const line of lines) {
        const requested = toNumber(line.quantity);
        const ok = await changeStock(tx, { sparePartId: line.sparePartId, delta: -requested });
        if (!ok) {
          shortages.push({
            sparePartId: line.sparePartId,
            sku: line.sparePart.sku,
            requested,
            onHand: toNumber(line.sparePart.quantityOnHand),
          });
        }
      }
      if (shortages.length > 0) {
        throw new ConflictError('INSUFFICIENT_STOCK', 'Not enough spare parts in stock', { items: shortages });
      }

      for (const line of lines) {
        await tx.inventoryTransaction.create({
          data: {
            sparePartId: line.sparePartId,
            type: 'WRITE_OFF',
            quantity: toDecimalString(-toNumber(line.quantity)),
            workOrderId: id,
            userId: user.id,
          },
        });
      }
      await tx.workOrderPart.updateMany({ where: { workOrderId: id }, data: { writtenOff: true } });

      return {
        workPerformed,
        laborMinutes,
        writtenOff: lines.map((l) => ({ sparePartId: l.sparePartId, sku: l.sparePart.sku, quantity: toNumber(l.quantity) })),
      };
    },
  });
}
