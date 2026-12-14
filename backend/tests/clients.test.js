import { api, createClientWithLocation, disconnect, loginAs, resetDatabase } from './helpers.js';

beforeEach(resetDatabase);
afterAll(disconnect);

const client = {
  name: 'Coffee Point',
  contactPerson: 'Oleh Bondar',
  phone: '+380 (67) 123-45-67',
  email: 'owner@coffeepoint.test',
  address: 'Lviv, Rynok 5',
};

test('a technician has no access to clients', async () => {
  const { auth } = await loginAs('TECHNICIAN');

  const res = await api().get('/api/clients').set(auth);

  expect(res.status).toBe(403);
});

test('a dispatcher creates a client and adds locations to it', async () => {
  const { auth } = await loginAs('DISPATCHER');

  const created = await api().post('/api/clients').set(auth).send(client);
  const location = await api()
    .post(`/api/clients/${created.body.id}/locations`)
    .set(auth)
    .send({ name: 'Cafe on Rynok', address: 'Lviv, Rynok 5' });
  const fetched = await api().get(`/api/clients/${created.body.id}`).set(auth);

  expect(created.status).toBe(201);
  expect(location.status).toBe(201);
  expect(fetched.status).toBe(200);
  expect(fetched.body.locations).toHaveLength(1);
  expect(fetched.body.locations[0]).toMatchObject({ name: 'Cafe on Rynok', clientId: created.body.id });
});

test('the list searches by name and reports the number of locations', async () => {
  const { auth } = await loginAs('DISPATCHER');
  await createClientWithLocation();
  await api().post('/api/clients').set(auth).send(client);

  const res = await api().get('/api/clients?search=fresh').set(auth);

  expect(res.status).toBe(200);
  expect(res.body.total).toBe(1);
  expect(res.body.items[0]).toMatchObject({ name: 'Fresh Market', locationCount: 1 });
});

test('PATCH changes only the given fields', async () => {
  const { auth } = await loginAs('DISPATCHER');
  const existing = await createClientWithLocation();

  const res = await api().patch(`/api/clients/${existing.id}`).set(auth).send({ phone: '+380509998877' });

  expect(res.status).toBe(200);
  expect(res.body).toMatchObject({ name: 'Fresh Market', phone: '+380509998877' });
});

test('PATCH with an empty body is rejected', async () => {
  const { auth } = await loginAs('DISPATCHER');
  const existing = await createClientWithLocation();

  const res = await api().patch(`/api/clients/${existing.id}`).set(auth).send({});

  expect(res.status).toBe(400);
});

test('an invalid phone number is rejected', async () => {
  const { auth } = await loginAs('DISPATCHER');

  const res = await api().post('/api/clients').set(auth).send({ ...client, phone: 'call me' });

  expect(res.status).toBe(400);
  expect(res.body.error.details.issues[0].path).toBe('phone');
});

test('adding a location to an unknown client returns 404', async () => {
  const { auth } = await loginAs('DISPATCHER');

  const res = await api()
    .post('/api/clients/00000000-0000-4000-8000-000000000000/locations')
    .set(auth)
    .send({ name: 'Nowhere', address: 'Nowhere' });

  expect(res.status).toBe(404);
});
