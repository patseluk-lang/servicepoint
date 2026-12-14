import { Router } from 'express';
import { z } from 'zod';
import { authenticate } from '../../middleware/auth.js';
import { validate } from '../../middleware/validate.js';
import { getProfile, login, logout, refresh } from './auth.service.js';

const refreshBody = { refreshToken: z.string().min(1).max(200) };

export const authRouter = Router();

authRouter.post(
  '/login',
  validate({ body: { email: z.email(), password: z.string().min(1).max(200) } }),
  async (req, res) => {
    const { email, password } = req.validated.body;
    res.json(await login(email, password));
  },
);

authRouter.post('/refresh', validate({ body: refreshBody }), async (req, res) => {
  res.json(await refresh(req.validated.body.refreshToken));
});

authRouter.post('/logout', validate({ body: refreshBody }), async (req, res) => {
  await logout(req.validated.body.refreshToken);
  res.status(204).end();
});

export const meRouter = Router();

meRouter.get('/', authenticate, async (req, res) => {
  res.json(await getProfile(req.user.id));
});
