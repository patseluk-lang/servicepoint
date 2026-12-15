import fs from 'node:fs/promises';
import { Router } from 'express';
import { NotFoundError } from '../../errors.js';
import { authenticate } from '../../middleware/auth.js';
import { idParam, validate } from '../../middleware/validate.js';
import { getAttachment } from '../workOrders/workOrders.service.js';
import { photoPath } from './upload.js';

export const attachmentsRouter = Router();

attachmentsRouter.use(authenticate);

attachmentsRouter.get('/:id', validate({ params: idParam }), async (req, res) => {
  const attachment = await getAttachment(req.user, req.validated.params.id);
  let file;
  try {
    file = await fs.readFile(photoPath(attachment.filePath));
  } catch {
    throw new NotFoundError('The photo file is missing on the server');
  }
  res.set('Cache-Control', 'private, max-age=86400');
  res.type(attachment.mimeType).send(file);
});
