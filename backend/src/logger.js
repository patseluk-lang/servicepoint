import pino from 'pino';
import { config } from './config.js';

export const logger = pino({
  level: config.logLevel,
  redact: ['req.headers.authorization', 'req.body.password', 'req.body.refreshToken'],
});
