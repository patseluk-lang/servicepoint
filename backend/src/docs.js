import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { Router } from 'express';
import swaggerUi from 'swagger-ui-express';
import YAML from 'yaml';

const specPath = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'openapi.yaml');

export const openApiSpec = YAML.parse(fs.readFileSync(specPath, 'utf8'));

export const docsRouter = Router();

docsRouter.get('/openapi.json', (req, res) => {
  res.json(openApiSpec);
});

docsRouter.use('/', swaggerUi.serve, swaggerUi.setup(openApiSpec));
