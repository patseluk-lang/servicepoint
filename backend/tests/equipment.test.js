import { api, createClientWithLocation, disconnect, loginAs, resetDatabase } from './helpers.js';
import { warrantyStatus } from '../src/modules/equipment/equipment.service.js';

beforeEach(resetDatabase);
afterAll(disconnect);

async function setup(role = 'DISPATCHER') {
  const session = await loginAs(role);
  const client = await createClientWithLocation();
  return { ...session, locationId: client.locations[0].id };
}

const unit = (locationId, overrides = {}) => ({
  locationId,
  name: 'Walk-in cooler',
  type: 'REFRIGERATION_UNIT',
  manufacturer: 'Polair',
  model: 'KXH-11.75',
  serialNumber: 'SN-0001',
  commissionedAt: '2023-03-15',
  warrantyUntil: '2099-03-15',
  ...overrides,
});

test('a dispatcher registers equipment with dates and warranty status', async () => {
  const { auth, locationId } = await setup();

  const res = await api().post('/api/equipment').set(auth).send(unit(locationId));

  expect(res.status).toBe(201);
  expect(res.body).toMatchObject({
    serialNumber: 'SN-0001',
    commissionedAt: '2023-03-15',
    warrantyUntil: '2099-03-15',
    warrantyStatus: 'ACTIVE',
  });
});

test('a technician can view equipment but cannot register it', async () => {
  const dispatcher = await setup();
  const created = await api().post('/api/equipment').set(dispatcher.auth).send(unit(dispatcher.locationId));
  const tech = await loginAs('TECHNICIAN');

  const view = await api().get(`/api/equipment/${created.body.id}`).set(tech.auth);
  const create = await api()
    .post('/api/equipment')
    .set(tech.auth)
    .send(unit(dispatcher.locationId, { serialNumber: 'SN-0002' }));

  expect(view.status).toBe(200);
  expect(view.body.location.client.name).toBe('Fresh Market');
  expect(create.status).toBe(403);
});

test('a duplicate serial number is rejected', async () => {
  const { auth, locationId } = await setup();
  await api().post('/api/equipment').set(auth).send(unit(locationId));

  const res = await api().post('/api/equipment').set(auth).send(unit(locationId, { name: 'Other' }));

  expect(res.status).toBe(409);
  expect(res.body.error.code).toBe('SERIAL_NUMBER_TAKEN');
});

test('an unknown location returns 404', async () => {
  const { auth } = await setup();

  const res = await api()
    .post('/api/equipment')
    .set(auth)
    .send(unit('00000000-0000-4000-8000-000000000000'));

  expect(res.status).toBe(404);
});

test('an impossible date is rejected', async () => {
  const { auth, locationId } = await setup();

  const res = await api()
    .post('/api/equipment')
    .set(auth)
    .send(unit(locationId, { warrantyUntil: '2024-02-30' }));

  expect(res.status).toBe(400);
});

test('the list filters by type and location', async () => {
  const { auth, locationId } = await setup();
  await api().post('/api/equipment').set(auth).send(unit(locationId));
  await api()
    .post('/api/equipment')
    .set(auth)
    .send(unit(locationId, { serialNumber: 'SN-0002', type: 'COFFEE_MACHINE', name: 'Espresso' }));

  const res = await api().get(`/api/equipment?type=COFFEE_MACHINE&locationId=${locationId}`).set(auth);

  expect(res.status).toBe(200);
  expect(res.body.total).toBe(1);
  expect(res.body.items[0].name).toBe('Espresso');
});

test('the QR endpoint returns a PNG image', async () => {
  const { auth, locationId } = await setup();
  const created = await api().post('/api/equipment').set(auth).send(unit(locationId));

  const res = await api().get(`/api/equipment/${created.body.id}/qr`).set(auth);

  expect(res.status).toBe(200);
  expect(res.headers['content-type']).toBe('image/png');
  expect(res.body.subarray(0, 4).toString('hex')).toBe('89504e47');
});

describe('warrantyStatus', () => {
  const today = new Date('2026-06-15T10:00:00Z');

  test.each([
    [null, 'UNKNOWN'],
    [new Date('2026-06-15T00:00:00Z'), 'ACTIVE'],
    [new Date('2026-06-14T00:00:00Z'), 'EXPIRED'],
  ])('%s gives %s', (until, expected) => {
    expect(warrantyStatus(until, today)).toBe(expected);
  });
});
