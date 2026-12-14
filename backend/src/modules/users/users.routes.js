import { Router } from 'express';
import { z } from 'zod';
import { authenticate, requireRole } from '../../middleware/auth.js';
import { idParam, partialBody, validate } from '../../middleware/validate.js';
import { paginationQuery } from '../../lib/pagination.js';
import { createUser, listUsers, updateUser } from './users.service.js';

const roleEnum = z.enum(['ADMIN', 'DISPATCHER', 'TECHNICIAN']);
const password = z.string().min(8).max(72);

export const usersRouter = Router();

usersRouter.use(authenticate, requireRole('ADMIN'));

usersRouter.get(
  '/',
  validate({
    query: {
      ...paginationQuery,
      role: roleEnum.optional(),
      isActive: z.enum(['true', 'false']).transform((v) => v === 'true').optional(),
      search: z.string().trim().min(1).max(100).optional(),
      sort: z.enum(['createdAt', 'email', 'fullName']).default('createdAt'),
      order: z.enum(['asc', 'desc']).default('desc'),
    },
  }),
  async (req, res) => {
    res.json(await listUsers(req.validated.query));
  },
);

usersRouter.post(
  '/',
  validate({
    body: {
      email: z.email(),
      password,
      fullName: z.string().trim().min(1).max(200),
      role: roleEnum,
    },
  }),
  async (req, res) => {
    res.status(201).json(await createUser(req.validated.body));
  },
);

usersRouter.patch(
  '/:id',
  validate({
    params: idParam,
    body: partialBody({
      fullName: z.string().trim().min(1).max(200).optional(),
      role: roleEnum.optional(),
      isActive: z.boolean().optional(),
      password: password.optional(),
    }),
  }),
  async (req, res) => {
    const { params, body } = req.validated;
    res.json(await updateUser(req.user, params.id, body));
  },
);
