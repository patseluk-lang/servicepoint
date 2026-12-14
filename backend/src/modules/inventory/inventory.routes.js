import { Router } from 'express';
import { z } from 'zod';
import { authenticate, requireRole } from '../../middleware/auth.js';
import { validate } from '../../middleware/validate.js';
import { runIdempotent, sendResult } from '../../lib/idempotency.js';
import { paginationQuery } from '../../lib/pagination.js';
import { quantity } from '../../lib/quantity.js';
import { createPart, listParts, recordTransaction } from './inventory.service.js';

const text = (max) => z.string().trim().min(1).max(max);

export const inventoryRouter = Router();

inventoryRouter.use(authenticate);

inventoryRouter.get(
  '/',
  validate({
    query: {
      ...paginationQuery,
      search: z.string().trim().min(1).max(100).optional(),
      lowStock: z.enum(['true', 'false']).transform((v) => v === 'true').optional(),
      sort: z.enum(['name', 'sku', 'quantityOnHand']).default('name'),
      order: z.enum(['asc', 'desc']).default('asc'),
    },
  }),
  async (req, res) => {
    res.json(await listParts(req.validated.query));
  },
);

inventoryRouter.post(
  '/parts',
  requireRole('ADMIN'),
  validate({
    body: {
      name: text(200),
      sku: text(100),
      manufacturer: text(200),
      unit: z.enum(['PCS', 'M', 'L', 'KG']),
      minQuantity: quantity.min(0).default(0),
    },
  }),
  async (req, res) => {
    const result = await runIdempotent(req, async (tx) => ({
      status: 201,
      body: await createPart(tx, req.validated.body),
    }));
    sendResult(res, result);
  },
);

inventoryRouter.post(
  '/transactions',
  requireRole('ADMIN'),
  validate({
    body: z
      .object({
        sparePartId: z.uuid(),
        type: z.enum(['RECEIPT', 'ADJUSTMENT']),
        quantity: quantity.refine((v) => v !== 0, { message: 'Quantity cannot be zero' }),
        comment: z.string().trim().min(1).max(1000).optional(),
      })
      .strict()
      .refine((body) => body.type !== 'RECEIPT' || body.quantity > 0, {
        message: 'A receipt must have a positive quantity',
        path: ['quantity'],
      }),
  }),
  async (req, res) => {
    const result = await runIdempotent(req, async (tx) => ({
      status: 201,
      body: await recordTransaction(tx, req.user, req.validated.body),
    }));
    sendResult(res, result);
  },
);
