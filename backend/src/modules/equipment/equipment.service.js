import QRCode from 'qrcode';
import { prisma } from '../../db.js';
import { ConflictError, NotFoundError } from '../../errors.js';
import { paginated, toSkipTake } from '../../lib/pagination.js';
import { formatNumber } from '../workOrders/workOrders.rules.js';

const toDate = (value) => (value ? new Date(`${value}T00:00:00Z`) : null);
const fromDate = (value) => (value ? value.toISOString().slice(0, 10) : null);

export function warrantyStatus(warrantyUntil, today = new Date()) {
  if (!warrantyUntil) return 'UNKNOWN';
  return fromDate(warrantyUntil) >= fromDate(today) ? 'ACTIVE' : 'EXPIRED';
}

function present(equipment) {
  return {
    ...equipment,
    commissionedAt: fromDate(equipment.commissionedAt),
    warrantyUntil: fromDate(equipment.warrantyUntil),
    warrantyStatus: warrantyStatus(equipment.warrantyUntil),
  };
}

export function qrPayload(id) {
  return `servicepoint:equipment:${id}`;
}

export async function listEquipment(query) {
  const where = {};
  if (query.locationId) where.locationId = query.locationId;
  if (query.type) where.type = query.type;
  if (query.search) {
    where.OR = [
      { name: { contains: query.search, mode: 'insensitive' } },
      { serialNumber: { contains: query.search, mode: 'insensitive' } },
      { model: { contains: query.search, mode: 'insensitive' } },
    ];
  }

  const [items, total] = await prisma.$transaction([
    prisma.equipment.findMany({ where, orderBy: { [query.sort]: query.order }, ...toSkipTake(query) }),
    prisma.equipment.count({ where }),
  ]);
  return paginated(items.map(present), total, query);
}

export async function createEquipment(data) {
  const location = await prisma.serviceLocation.findUnique({ where: { id: data.locationId } });
  if (!location) {
    throw new NotFoundError('Service location not found');
  }

  try {
    const equipment = await prisma.equipment.create({
      data: {
        ...data,
        commissionedAt: toDate(data.commissionedAt),
        warrantyUntil: toDate(data.warrantyUntil),
      },
    });
    return present(equipment);
  } catch (err) {
    if (err.code === 'P2002') {
      throw new ConflictError('SERIAL_NUMBER_TAKEN', 'Equipment with this serial number already exists');
    }
    throw err;
  }
}

export async function getEquipment(id) {
  const equipment = await prisma.equipment.findUnique({
    where: { id },
    include: {
      location: {
        select: {
          id: true,
          name: true,
          address: true,
          client: { select: { id: true, name: true } },
        },
      },
    },
  });
  if (!equipment) {
    throw new NotFoundError('Equipment not found');
  }
  return present(equipment);
}

export async function equipmentQrPng(id) {
  const exists = await prisma.equipment.findUnique({ where: { id }, select: { id: true } });
  if (!exists) {
    throw new NotFoundError('Equipment not found');
  }
  return QRCode.toBuffer(qrPayload(id), { type: 'png', width: 512, margin: 2 });
}

// Previous repairs, installed parts and open work orders of one unit, for the technician who scans its QR code.
export async function getEquipmentHistory(id) {
  const equipment = await getEquipment(id);
  const workOrders = await prisma.workOrder.findMany({
    where: { equipmentId: id, status: { not: 'CANCELLED' } },
    orderBy: { createdAt: 'desc' },
    select: {
      id: true,
      number: true,
      status: true,
      priority: true,
      faultCategory: true,
      problemDescription: true,
      diagnosticsText: true,
      workPerformed: true,
      createdAt: true,
      completedAt: true,
      technician: { select: { id: true, fullName: true } },
    },
  });

  const installed = await prisma.workOrderPart.findMany({
    where: { writtenOff: true, workOrder: { equipmentId: id } },
    orderBy: { workOrder: { completedAt: 'desc' } },
    select: {
      quantity: true,
      sparePart: { select: { id: true, name: true, sku: true, unit: true } },
      workOrder: { select: { id: true, number: true, completedAt: true } },
    },
  });

  const shaped = workOrders.map((wo) => ({ ...wo, number: formatNumber(wo.number) }));
  return {
    equipment,
    activeWorkOrders: shaped.filter((wo) => wo.status !== 'COMPLETED'),
    completedWorkOrders: shaped.filter((wo) => wo.status === 'COMPLETED'),
    installedParts: installed.map(({ quantity, sparePart, workOrder }) => ({
      sparePart,
      quantity: Number(quantity),
      workOrder: { ...workOrder, number: formatNumber(workOrder.number) },
    })),
  };
}
