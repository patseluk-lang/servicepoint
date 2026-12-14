import { app, api } from './helpers.js';
import { openApiSpec } from '../src/docs.js';

const HTTP_METHODS = ['get', 'post', 'put', 'patch', 'delete'];

// Walks the Express 5 router tree and returns every registered route as "METHOD /path".
function collectRoutes(stack, prefix = '') {
  const routes = [];
  for (const layer of stack) {
    if (layer.route) {
      const fullPath = `${prefix}${layer.route.path}`.replace(/\/$/, '') || '/';
      for (const method of Object.keys(layer.route.methods)) {
        routes.push(`${method.toUpperCase()} ${fullPath}`);
      }
    } else if (layer.handle?.stack && typeof layer.rawPath === 'string') {
      routes.push(...collectRoutes(layer.handle.stack, `${prefix}${layer.rawPath}`));
    }
  }
  return routes;
}

function documentedRoutes() {
  const base = openApiSpec.servers[0].url;
  return Object.entries(openApiSpec.paths).flatMap(([path, item]) =>
    HTTP_METHODS.filter((m) => item[m]).map(
      (m) => `${m.toUpperCase()} ${base}${path.replace(/\{(\w+)\}/g, ':$1')}`,
    ),
  );
}

test('every API route is documented and every documented route exists', () => {
  const implemented = collectRoutes(app.router.stack)
    .filter((route) => !route.includes('/api/docs'))
    .sort();

  expect(implemented.length).toBeGreaterThan(0);
  expect(documentedRoutes().sort()).toEqual(implemented);
});

test('the specification is served as JSON', async () => {
  const res = await api().get('/api/docs/openapi.json');

  expect(res.status).toBe(200);
  expect(res.body.openapi).toBe('3.0.3');
});
