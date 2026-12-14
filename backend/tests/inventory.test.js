import { api, createEquipment, disconnect, loginAs, resetDatabase } from './helpers.js';
import { prisma } from '../src/db.js';

beforeEach(resetDatabase);
afterAll(disconnect);

async function createPart(admin, overrides = {}) {
  const res = await api()
    .post('/api/inventory/parts')
    .set(admin.auth)
    .send({ name: 'Compressor relay', sku: 'REL-100', manufacturer: 'Danfoss', unit: 'PCS', minQuantity: 2, ...overrides });
  expect(res.status).toBe(201);
  return res.body;
}

async function receive(admin, part, quantity) {
  const res = await api()
    .post('/api/inventory/transactions')
    .set(admin.auth)
    .send({ sparePartId: part.id, type: 'RECEIPT', quantity });
  expect(res.status).toBe(201);
  return res.body.sparePart;
}

// Creates a work order that is IN_PROGRESS with the given technician.
async function orderInProgress(dispatcher, tech) {
  const equipment = await createEquipment();
  let res = await api()
    .post('/api/work-orders')
    .set(dispatcher.auth)
    .send({ equipmentId: equipment.id, problemDescription: 'Not cooling', faultCategory: 'REFRIGERATION' });
  let order = res.body;
  for (const [session, action, body] of [
    [dispatcher, 'assign', { technicianId: tech.user.id }],
    [tech, 'accept', {}],
    [tech, 'start', {}],
  ]) {
    res = await api()
      .post(`/api/work-orders/${order.id}/${action}`)
      .set(session.auth)
      .send({ version: order.version, ...body });
    expect(res.status).toBe(200);
    order = res.body;
  }
  return { order, equipment };
}

function addPart(tech, order, part, quantity) {
  return api()
    .post(`/api/work-orders/${order.id}/parts`)
    .set(tech.auth)
    .send({ version: order.version, sparePartId: part.id, quantity });
}

function complete(tech, order) {
  return api()
    .post(`/api/work-orders/${order.id}/complete`)
    .set(tech.auth)
    .send({ version: order.version, workPerformed: 'Replaced the relay', laborMinutes: 45 });
}

async function stockOf(part) {
  const row = await prisma.sparePart.findUnique({ where: { id: part.id } });
  return Number(row.quantityOnHand);
}

async function setup() {
  const admin = await loginAs('ADMIN');
  const dispatcher = await loginAs('DISPATCHER');
  const tech = await loginAs('TECHNICIAN');
  return { admin, dispatcher, tech };
}

describe('spare parts catalogue', () => {
  test('an admin creates a part and receives stock; everyone can read the catalogue', async () => {
    const { admin, tech } = await setup();
    const part = await createPart(admin);

    const after = await receive(admin, part, 5);
    const list = await api().get('/api/inventory').set(tech.auth);

    expect(part).toMatchObject({ quantityOnHand: 0, minQuantity: 2, isLow: true });
    expect(after).toMatchObject({ quantityOnHand: 5, isLow: false });
    expect(list.body.items[0]).toMatchObject({ sku: 'REL-100', quantityOnHand: 5 });
  });

  test('the low stock filter compares stock with the minimum of each part', async () => {
    const { admin } = await setup();
    const low = await createPart(admin, { sku: 'LOW-1', minQuantity: 3 });
    const fine = await createPart(admin, { sku: 'OK-1', minQuantity: 1 });
    await receive(admin, low, 3);
    await receive(admin, fine, 10);

    const res = await api().get('/api/inventory?lowStock=true').set(admin.auth);

    expect(res.body.items.map((p) => p.sku)).toEqual(['LOW-1']);
  });

  test('fractional quantities keep three decimals', async () => {
    const { admin } = await setup();
    const cable = await createPart(admin, { sku: 'CAB-1', unit: 'M', minQuantity: 0.5 });

    const after = await receive(admin, cable, 12.345);
    const bad = await api()
      .post('/api/inventory/transactions')
      .set(admin.auth)
      .send({ sparePartId: cable.id, type: 'RECEIPT', quantity: 0.0001 });

    expect(after.quantityOnHand).toBe(12.345);
    expect(bad.status).toBe(400);
  });

  test('only an admin manages the catalogue', async () => {
    const { dispatcher, tech } = await setup();

    for (const session of [dispatcher, tech]) {
      const res = await api()
        .post('/api/inventory/parts')
        .set(session.auth)
        .send({ name: 'X', sku: 'X-1', manufacturer: 'X', unit: 'PCS' });
      expect(res.status).toBe(403);
    }
  });

  test('a duplicate SKU is rejected', async () => {
    const { admin } = await setup();
    await createPart(admin);

    const res = await api()
      .post('/api/inventory/parts')
      .set(admin.auth)
      .send({ name: 'Other', sku: 'REL-100', manufacturer: 'X', unit: 'PCS' });

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('SKU_TAKEN');
  });

  test('an adjustment cannot take the stock below zero', async () => {
    const { admin } = await setup();
    const part = await createPart(admin);
    await receive(admin, part, 2);

    const res = await api()
      .post('/api/inventory/transactions')
      .set(admin.auth)
      .send({ sparePartId: part.id, type: 'ADJUSTMENT', quantity: -3 });

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INSUFFICIENT_STOCK');
    expect(await stockOf(part)).toBe(2);
  });

  test('the database itself refuses a negative stock', async () => {
    const { admin } = await setup();
    const part = await createPart(admin);

    await expect(
      prisma.sparePart.update({ where: { id: part.id }, data: { quantityOnHand: '-1' } }),
    ).rejects.toThrow(/quantity_on_hand_check/);
  });
});

describe('parts in a work order', () => {
  test('adding the same part again replaces the quantity, and the line can be removed', async () => {
    const { admin, dispatcher, tech } = await setup();
    const part = await createPart(admin);
    await receive(admin, part, 1);
    let { order } = await orderInProgress(dispatcher, tech);

    let res = await addPart(tech, order, part, 1);
    order = res.body;
    res = await addPart(tech, order, part, 3);
    order = res.body;

    expect(order.parts).toHaveLength(1);
    expect(order.parts[0]).toMatchObject({ quantity: 3, writtenOff: false, enoughStock: false });
    expect(await stockOf(part)).toBe(1);

    const removed = await api()
      .delete(`/api/work-orders/${order.id}/parts/${order.parts[0].id}?version=${order.version}`)
      .set(tech.auth);
    expect(removed.status).toBe(200);
    expect(removed.body.parts).toEqual([]);
  });

  test('parts cannot be recorded before the work has started', async () => {
    const { admin, dispatcher, tech } = await setup();
    const part = await createPart(admin);
    const equipment = await createEquipment();
    const created = await api()
      .post('/api/work-orders')
      .set(dispatcher.auth)
      .send({ equipmentId: equipment.id, problemDescription: 'x', faultCategory: 'OTHER' });
    const assigned = await api()
      .post(`/api/work-orders/${created.body.id}/assign`)
      .set(dispatcher.auth)
      .send({ version: 1, technicianId: tech.user.id });

    const res = await addPart(tech, assigned.body, part, 1);

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INVALID_STATUS');
  });
});

describe('completing a work order', () => {
  test('writes off the parts, records the movements and closes the work order', async () => {
    const { admin, dispatcher, tech } = await setup();
    const relay = await createPart(admin);
    const cable = await createPart(admin, { sku: 'CAB-1', unit: 'M' });
    await receive(admin, relay, 5);
    await receive(admin, cable, 10);
    let { order, equipment } = await orderInProgress(dispatcher, tech);
    order = (await addPart(tech, order, relay, 2)).body;
    order = (await addPart(tech, order, cable, 1.5)).body;

    const res = await complete(tech, order);
    const writeOffs = await prisma.inventoryTransaction.findMany({ where: { workOrderId: order.id } });
    const history = await api().get(`/api/equipment/${equipment.id}/history`).set(tech.auth);

    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ status: 'COMPLETED', workPerformed: 'Replaced the relay', laborMinutes: 45 });
    expect(res.body.parts.every((p) => p.writtenOff)).toBe(true);
    expect(await stockOf(relay)).toBe(3);
    expect(await stockOf(cable)).toBe(8.5);
    expect(writeOffs.map((t) => [t.type, Number(t.quantity)]).sort((a, b) => a[1] - b[1])).toEqual([
      ['WRITE_OFF', -2],
      ['WRITE_OFF', -1.5],
    ]);
    expect(history.body.completedWorkOrders.map((o) => o.id)).toEqual([order.id]);
    expect(history.body.installedParts.map((p) => p.sparePart.sku).sort()).toEqual(['CAB-1', 'REL-100']);
  });

  test('a shortage rolls everything back', async () => {
    const { admin, dispatcher, tech } = await setup();
    const relay = await createPart(admin);
    const cable = await createPart(admin, { sku: 'CAB-1', unit: 'M' });
    await receive(admin, relay, 5);
    await receive(admin, cable, 1);
    let { order } = await orderInProgress(dispatcher, tech);
    order = (await addPart(tech, order, relay, 2)).body;
    order = (await addPart(tech, order, cable, 4)).body;

    const res = await complete(tech, order);
    const current = await api().get(`/api/work-orders/${order.id}`).set(tech.auth);
    const movements = await prisma.inventoryTransaction.count({ where: { workOrderId: order.id } });

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INSUFFICIENT_STOCK');
    expect(res.body.error.details.items).toEqual([
      expect.objectContaining({ sku: 'CAB-1', requested: 4, onHand: 1 }),
    ]);
    expect(current.body).toMatchObject({ status: 'IN_PROGRESS', version: order.version });
    expect(await stockOf(relay)).toBe(5);
    expect(await stockOf(cable)).toBe(1);
    expect(movements).toBe(0);
  });

  test('two work orders competing for the last unit: one completes, the stock never goes negative', async () => {
    const { admin, dispatcher, tech } = await setup();
    const relay = await createPart(admin);
    await receive(admin, relay, 1);
    let first = (await orderInProgress(dispatcher, tech)).order;
    let second = (await orderInProgress(dispatcher, tech)).order;
    first = (await addPart(tech, first, relay, 1)).body;
    second = (await addPart(tech, second, relay, 1)).body;

    const results = await Promise.all([complete(tech, first), complete(tech, second)]);

    expect(results.map((r) => r.status).sort()).toEqual([200, 409]);
    expect(await stockOf(relay)).toBe(0);
  });

  test('a repeated completion with the same Idempotency-Key does not write off twice', async () => {
    const { admin, dispatcher, tech } = await setup();
    const relay = await createPart(admin);
    await receive(admin, relay, 5);
    let { order } = await orderInProgress(dispatcher, tech);
    order = (await addPart(tech, order, relay, 2)).body;

    const first = await complete(tech, order).set({ 'Idempotency-Key': 'complete-once-1' });
    const retry = await complete(tech, order).set({ 'Idempotency-Key': 'complete-once-1' });

    expect(first.status).toBe(200);
    expect(retry.status).toBe(200);
    expect(retry.headers['idempotent-replayed']).toBe('true');
    expect(await stockOf(relay)).toBe(3);
  });

  test('a completed work order cannot be edited as if the repair never happened', async () => {
    const { admin, dispatcher, tech } = await setup();
    const relay = await createPart(admin);
    await receive(admin, relay, 5);
    let { order } = await orderInProgress(dispatcher, tech);
    order = (await addPart(tech, order, relay, 1)).body;
    const done = (await complete(tech, order)).body;

    const attempts = await Promise.all([
      addPart(tech, done, relay, 2),
      api().patch(`/api/work-orders/${done.id}`).set(dispatcher.auth).send({ version: done.version, priority: 'LOW' }),
      api().post(`/api/work-orders/${done.id}/cancel`).set(dispatcher.auth).send({ version: done.version }),
      api().delete(`/api/work-orders/${done.id}/parts/${done.parts[0].id}?version=${done.version}`).set(tech.auth),
    ]);

    expect(attempts.map((r) => r.status)).toEqual([409, 409, 409, 409]);
    expect(attempts.every((r) => r.body.error.code === 'WORK_ORDER_CLOSED')).toBe(true);
    expect(await stockOf(relay)).toBe(4);
  });

  test('only a work order in progress can be completed', async () => {
    const { dispatcher, tech } = await setup();
    let { order } = await orderInProgress(dispatcher, tech);
    order = (
      await api().post(`/api/work-orders/${order.id}/wait-parts`).set(tech.auth).send({ version: order.version })
    ).body;

    const res = await complete(tech, order);

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INVALID_STATUS');
  });
});
