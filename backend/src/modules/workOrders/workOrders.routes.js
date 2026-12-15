import { Router } from 'express';
import { z } from 'zod';
import { authenticate, requireRole } from '../../middleware/auth.js';
import { idParam, partialBody, validate } from '../../middleware/validate.js';
import { runIdempotent, sendResult } from '../../lib/idempotency.js';
import { paginationQuery } from '../../lib/pagination.js';
import { quantity } from '../../lib/quantity.js';
import { receivePhoto, removePhoto, savePhoto } from '../attachments/upload.js';
import {
  addAttachment,
  addComment,
  assignTechnician,
  changeStatus,
  completeWorkOrder,
  createWorkOrder,
  getHistory,
  getWorkOrder,
  listWorkOrders,
  recordDiagnostics,
  removePart,
  setPart,
  updateWorkOrder,
} from './workOrders.service.js';
import { STATUS } from './workOrders.rules.js';

const statusEnum = z.enum(Object.values(STATUS));
const priorityEnum = z.enum(['LOW', 'NORMAL', 'HIGH', 'CRITICAL']);
const faultCategoryEnum = z.enum(['REFRIGERATION', 'ELECTRICAL', 'MECHANICAL', 'CONTROL_SYSTEM', 'OTHER']);
const version = z.number().int().min(1);
const longText = z.string().trim().min(1).max(5000);

const office = requireRole('ADMIN', 'DISPATCHER');

export const workOrdersRouter = Router();

workOrdersRouter.use(authenticate);

workOrdersRouter.get(
  '/',
  validate({
    query: {
      ...paginationQuery,
      status: z.preprocess((v) => (v === undefined ? v : [v].flat()), z.array(statusEnum)).optional(),
      priority: priorityEnum.optional(),
      technicianId: z.uuid().optional(),
      clientId: z.uuid().optional(),
      equipmentId: z.uuid().optional(),
      updatedSince: z.iso.datetime({ offset: true }).transform((v) => new Date(v)).optional(),
      sort: z.enum(['createdAt', 'dueAt', 'priority', 'updatedAt']).default('createdAt'),
      order: z.enum(['asc', 'desc']).default('desc'),
    },
  }),
  async (req, res) => {
    res.json(await listWorkOrders(req.user, req.validated.query));
  },
);

workOrdersRouter.post(
  '/',
  office,
  validate({
    body: {
      equipmentId: z.uuid(),
      problemDescription: longText,
      faultCategory: faultCategoryEnum,
      priority: priorityEnum.default('NORMAL'),
      dueAt: z.iso.datetime({ offset: true }).transform((v) => new Date(v)).optional(),
    },
  }),
  async (req, res) => {
    const result = await runIdempotent(req, async (tx) => ({
      status: 201,
      body: await createWorkOrder(tx, req.user, req.validated.body),
    }));
    sendResult(res, result);
  },
);

workOrdersRouter.get('/:id', validate({ params: idParam }), async (req, res) => {
  res.json(await getWorkOrder(req.user, req.validated.params.id));
});

workOrdersRouter.patch(
  '/:id',
  office,
  validate({
    params: idParam,
    body: partialBody({
      version,
      priority: priorityEnum.optional(),
      dueAt: z.iso.datetime({ offset: true }).transform((v) => new Date(v)).nullable().optional(),
      problemDescription: longText.optional(),
      faultCategory: faultCategoryEnum.optional(),
    }).refine((body) => Object.keys(body).length > 1, { message: 'Nothing to change' }),
  }),
  async (req, res) => {
    const { params, body } = req.validated;
    const result = await changeAndReturn(req, (tx) => updateWorkOrder(tx, req.user, params.id, body));
    sendResult(res, result);
  },
);

workOrdersRouter.get('/:id/history', validate({ params: idParam }), async (req, res) => {
  res.json(await getHistory(req.user, req.validated.params.id));
});

workOrdersRouter.post(
  '/:id/assign',
  validate({ params: idParam, body: { version, technicianId: z.uuid() } }),
  async (req, res) => {
    const { params, body } = req.validated;
    sendResult(res, await changeAndReturn(req, (tx) => assignTechnician(tx, req.user, params.id, body)));
  },
);

for (const action of ['accept', 'start', 'wait-parts', 'resume']) {
  workOrdersRouter.post(`/:id/${action}`, validate({ params: idParam, body: { version } }), async (req, res) => {
    const { params, body } = req.validated;
    sendResult(res, await changeAndReturn(req, (tx) => changeStatus(tx, req.user, params.id, action, body)));
  });
}

workOrdersRouter.post(
  '/:id/cancel',
  validate({ params: idParam, body: { version, reason: z.string().trim().min(1).max(1000).optional() } }),
  async (req, res) => {
    const { params, body } = req.validated;
    sendResult(res, await changeAndReturn(req, (tx) => changeStatus(tx, req.user, params.id, 'cancel', body)));
  },
);

workOrdersRouter.post(
  '/:id/diagnostics',
  validate({ params: idParam, body: { version, text: longText } }),
  async (req, res) => {
    const { params, body } = req.validated;
    sendResult(res, await changeAndReturn(req, (tx) => recordDiagnostics(tx, req.user, params.id, body)));
  },
);

workOrdersRouter.post(
  '/:id/parts',
  validate({
    params: idParam,
    body: { version, sparePartId: z.uuid(), quantity: quantity.refine((v) => v > 0, { message: 'Must be positive' }) },
  }),
  async (req, res) => {
    const { params, body } = req.validated;
    sendResult(res, await changeAndReturn(req, (tx) => setPart(tx, req.user, params.id, body)));
  },
);

// DELETE carries the version in the query string, because a DELETE request should not have a body.
workOrdersRouter.delete(
  '/:id/parts/:lineId',
  validate({
    params: { id: z.uuid(), lineId: z.uuid() },
    query: { version: z.coerce.number().int().min(1) },
  }),
  async (req, res) => {
    const { params, query } = req.validated;
    const body = { version: query.version, lineId: params.lineId };
    sendResult(res, await changeAndReturn(req, (tx) => removePart(tx, req.user, params.id, body)));
  },
);

workOrdersRouter.post(
  '/:id/complete',
  validate({
    params: idParam,
    body: {
      version,
      workPerformed: longText,
      laborMinutes: z.number().int().min(1).max(10080),
    },
  }),
  async (req, res) => {
    const { params, body } = req.validated;
    sendResult(res, await changeAndReturn(req, (tx) => completeWorkOrder(tx, req.user, params.id, body)));
  },
);

workOrdersRouter.post(
  '/:id/comments',
  validate({ params: idParam, body: { text: z.string().trim().min(1).max(2000) } }),
  async (req, res) => {
    const { params, body } = req.validated;
    const result = await runIdempotent(req, async (tx) => ({
      status: 201,
      body: await addComment(tx, req.user, params.id, body),
    }));
    sendResult(res, result);
  },
);

workOrdersRouter.post('/:id/attachments', validate({ params: idParam }), receivePhoto, async (req, res) => {
  const { buffer, mimeType, extension } = req.photo;
  const saved = [];
  try {
    const result = await runIdempotent(req, async (tx) => ({
      status: 201,
      body: await addAttachment(
        tx,
        req.user,
        req.validated.params.id,
        { mimeType, sizeBytes: buffer.length, extension },
        async (fileName) => {
          await savePhoto(fileName, buffer);
          saved.push(fileName);
        },
      ),
    }));
    sendResult(res, result);
  } catch (err) {
    // The transaction was rolled back, so a file written during it has no record and is removed.
    await Promise.all(saved.map(removePhoto));
    throw err;
  }
});

// Runs a change that returns the updated work order (status 200) with Idempotency-Key support.
function changeAndReturn(req, change) {
  return runIdempotent(req, async (tx) => ({ status: 200, body: await change(tx) }));
}
