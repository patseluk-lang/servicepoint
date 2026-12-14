import { Router } from 'express';
import { z } from 'zod';
import { authenticate, requireRole } from '../../middleware/auth.js';
import { idParam, validate } from '../../middleware/validate.js';
import { paginationQuery } from '../../lib/pagination.js';
import {
  createEquipment,
  equipmentQrPng,
  getEquipment,
  getEquipmentHistory,
  listEquipment,
} from './equipment.service.js';

const equipmentType = z.enum([
  'REFRIGERATION_UNIT',
  'FREEZER',
  'INDUSTRIAL_OVEN',
  'COFFEE_MACHINE',
  'AIR_CONDITIONER',
  'VENTILATION',
  'OTHER',
]);
const text = (max) => z.string().trim().min(1).max(max);

export const equipmentRouter = Router();

equipmentRouter.use(authenticate);

equipmentRouter.get(
  '/',
  validate({
    query: {
      ...paginationQuery,
      locationId: z.uuid().optional(),
      type: equipmentType.optional(),
      search: z.string().trim().min(1).max(100).optional(),
      sort: z.enum(['name', 'createdAt', 'warrantyUntil']).default('name'),
      order: z.enum(['asc', 'desc']).default('asc'),
    },
  }),
  async (req, res) => {
    res.json(await listEquipment(req.validated.query));
  },
);

equipmentRouter.post(
  '/',
  requireRole('ADMIN', 'DISPATCHER'),
  validate({
    body: {
      locationId: z.uuid(),
      name: text(200),
      type: equipmentType,
      manufacturer: text(200),
      model: text(200),
      serialNumber: text(100),
      commissionedAt: z.iso.date().optional(),
      warrantyUntil: z.iso.date().optional(),
    },
  }),
  async (req, res) => {
    res.status(201).json(await createEquipment(req.validated.body));
  },
);

equipmentRouter.get('/:id', validate({ params: idParam }), async (req, res) => {
  res.json(await getEquipment(req.validated.params.id));
});

equipmentRouter.get('/:id/history', validate({ params: idParam }), async (req, res) => {
  res.json(await getEquipmentHistory(req.validated.params.id));
});

equipmentRouter.get('/:id/qr', validate({ params: idParam }), async (req, res) => {
  const png = await equipmentQrPng(req.validated.params.id);
  res.type('png').send(png);
});
