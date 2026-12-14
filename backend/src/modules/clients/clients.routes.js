import { Router } from 'express';
import { z } from 'zod';
import { authenticate, requireRole } from '../../middleware/auth.js';
import { idParam, partialBody, validate } from '../../middleware/validate.js';
import { paginationQuery } from '../../lib/pagination.js';
import { addLocation, createClient, getClient, listClients, updateClient } from './clients.service.js';

const text = (max) => z.string().trim().min(1).max(max);
const phone = z.string().trim().regex(/^\+?[0-9 ()-]{5,20}$/, 'Invalid phone number');

const clientFields = {
  name: text(200),
  contactPerson: text(200),
  phone,
  email: z.email(),
  address: text(500),
};

export const clientsRouter = Router();

clientsRouter.use(authenticate, requireRole('ADMIN', 'DISPATCHER'));

clientsRouter.get(
  '/',
  validate({
    query: {
      ...paginationQuery,
      search: z.string().trim().min(1).max(100).optional(),
      sort: z.enum(['name', 'createdAt']).default('name'),
      order: z.enum(['asc', 'desc']).default('asc'),
    },
  }),
  async (req, res) => {
    res.json(await listClients(req.validated.query));
  },
);

clientsRouter.post('/', validate({ body: clientFields }), async (req, res) => {
  res.status(201).json(await createClient(req.validated.body));
});

clientsRouter.get('/:id', validate({ params: idParam }), async (req, res) => {
  res.json(await getClient(req.validated.params.id));
});

clientsRouter.patch(
  '/:id',
  validate({
    params: idParam,
    body: partialBody(Object.fromEntries(Object.entries(clientFields).map(([k, v]) => [k, v.optional()]))),
  }),
  async (req, res) => {
    const { params, body } = req.validated;
    res.json(await updateClient(params.id, body));
  },
);

clientsRouter.post(
  '/:id/locations',
  validate({
    params: idParam,
    body: { name: text(200), address: text(500), contactPhone: phone.optional() },
  }),
  async (req, res) => {
    const { params, body } = req.validated;
    res.status(201).json(await addLocation(params.id, body));
  },
);
