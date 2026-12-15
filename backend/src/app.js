import express from 'express';
import helmet from 'helmet';
import { pinoHttp } from 'pino-http';
import { prisma } from './db.js';
import { docsRouter } from './docs.js';
import { logger } from './logger.js';
import { errorHandler, notFoundHandler } from './middleware/errorHandler.js';
import { attachmentsRouter } from './modules/attachments/attachments.routes.js';
import { authRouter, meRouter } from './modules/auth/auth.routes.js';
import { clientsRouter } from './modules/clients/clients.routes.js';
import { equipmentRouter } from './modules/equipment/equipment.routes.js';
import { inventoryRouter } from './modules/inventory/inventory.routes.js';
import { usersRouter } from './modules/users/users.routes.js';
import { workOrdersRouter } from './modules/workOrders/workOrders.routes.js';

export function createApp() {
  const app = express();

  app.use(helmet());
  app.use(pinoHttp({ logger }));
  app.use(express.json({ limit: '1mb' }));

  app.get('/api/health', async (req, res) => {
    try {
      await prisma.$queryRaw`SELECT 1`;
      res.json({ status: 'ok', database: 'ok' });
    } catch (err) {
      req.log.error({ err }, 'Database health check failed');
      res.status(503).json({ status: 'error', database: 'unavailable' });
    }
  });

  app.use('/api/docs', docsRouter);
  app.use('/api/auth', authRouter);
  app.use('/api/me', meRouter);
  app.use('/api/users', usersRouter);
  app.use('/api/clients', clientsRouter);
  app.use('/api/equipment', equipmentRouter);
  app.use('/api/work-orders', workOrdersRouter);
  app.use('/api/inventory', inventoryRouter);
  app.use('/api/attachments', attachmentsRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
