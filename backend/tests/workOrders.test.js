import { api, createEquipment, disconnect, loginAs, resetDatabase } from './helpers.js';

beforeEach(resetDatabase);
afterAll(disconnect);

async function scenario() {
  const dispatcher = await loginAs('DISPATCHER');
  const tech = await loginAs('TECHNICIAN');
  const equipment = await createEquipment();
  return { dispatcher, tech, equipment };
}

async function createOrder(dispatcher, equipment, overrides = {}) {
  const res = await api()
    .post('/api/work-orders')
    .set(dispatcher.auth)
    .send({
      equipmentId: equipment.id,
      problemDescription: 'Cooler does not hold temperature',
      faultCategory: 'REFRIGERATION',
      priority: 'HIGH',
      ...overrides,
    });
  expect(res.status).toBe(201);
  return res.body;
}

function act(session, order, action, body = {}) {
  return api()
    .post(`/api/work-orders/${order.id}/${action}`)
    .set(session.auth)
    .send({ version: order.version, ...body });
}

// Moves an order through the given actions and returns its latest state.
async function runActions(order, steps) {
  let current = order;
  for (const [session, action, body] of steps) {
    const res = await act(session, current, action, body);
    expect(res.status).toBe(200);
    current = res.body;
  }
  return current;
}

describe('creating work orders', () => {
  test('takes client and location from the equipment and starts in NEW', async () => {
    const { dispatcher, equipment } = await scenario();

    const order = await createOrder(dispatcher, equipment);

    expect(order).toMatchObject({
      number: 'WO-000001',
      status: 'NEW',
      priority: 'HIGH',
      version: 1,
      equipment: { id: equipment.id },
      location: { id: equipment.locationId },
      technician: null,
    });
    expect(order.client.name).toBe('Fresh Market');
  });

  test('a technician cannot create work orders', async () => {
    const { tech, equipment } = await scenario();

    const res = await api()
      .post('/api/work-orders')
      .set(tech.auth)
      .send({ equipmentId: equipment.id, problemDescription: 'x', faultCategory: 'OTHER' });

    expect(res.status).toBe(403);
  });
});

describe('status flow', () => {
  test('goes through the whole flow and records every step in the history', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);

    const final = await runActions(order, [
      [dispatcher, 'assign', { technicianId: tech.user.id }],
      [tech, 'accept'],
      [tech, 'start'],
      [tech, 'diagnostics', { text: 'Compressor relay is burnt' }],
      [tech, 'wait-parts'],
      [tech, 'resume'],
    ]);
    const history = await api().get(`/api/work-orders/${order.id}/history`).set(dispatcher.auth);

    expect(final).toMatchObject({ status: 'IN_PROGRESS', version: 7, diagnosticsText: 'Compressor relay is burnt' });
    expect(history.body.map((h) => h.action)).toEqual([
      'CREATED',
      'ASSIGNED',
      'ACCEPTED',
      'STARTED',
      'DIAGNOSTICS_RECORDED',
      'WAITING_FOR_PARTS',
      'RESUMED',
    ]);
    expect(history.body[1]).toMatchObject({ fromStatus: 'NEW', toStatus: 'ASSIGNED', user: { id: dispatcher.user.id } });
  });

  test('rejects a transition that is not allowed from the current status', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    const assigned = await runActions(order, [[dispatcher, 'assign', { technicianId: tech.user.id }]]);

    const res = await act(tech, assigned, 'start');

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INVALID_TRANSITION');
  });

  test('a dispatcher cannot run technician actions', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    const assigned = await runActions(order, [[dispatcher, 'assign', { technicianId: tech.user.id }]]);

    const res = await act(dispatcher, assigned, 'accept');

    expect(res.status).toBe(403);
  });

  test('only an active technician can be assigned', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);

    const res = await act(dispatcher, order, 'assign', { technicianId: dispatcher.user.id });

    expect(res.status).toBe(422);
    expect(res.body.error.code).toBe('INVALID_TECHNICIAN');
  });

  test('a cancelled work order cannot be changed any more', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    const cancelled = await runActions(order, [[dispatcher, 'cancel', { reason: 'Client fixed it' }]]);

    const patch = await api()
      .patch(`/api/work-orders/${order.id}`)
      .set(dispatcher.auth)
      .send({ version: cancelled.version, priority: 'LOW' });
    const comment = await api()
      .post(`/api/work-orders/${order.id}/comments`)
      .set(dispatcher.auth)
      .send({ text: 'Reopen?' });

    expect(cancelled.status).toBe('CANCELLED');
    expect(patch.status).toBe(409);
    expect(patch.body.error.code).toBe('WORK_ORDER_CLOSED');
    expect(comment.status).toBe(409);
  });
});

describe('technician visibility', () => {
  test('a technician sees only work orders assigned to them', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const other = await loginAs('TECHNICIAN');
    const mine = await createOrder(dispatcher, equipment);
    const theirs = await createOrder(dispatcher, equipment);
    await runActions(mine, [[dispatcher, 'assign', { technicianId: tech.user.id }]]);
    await runActions(theirs, [[dispatcher, 'assign', { technicianId: other.user.id }]]);

    const list = await api().get('/api/work-orders').set(tech.auth);
    const foreign = await api().get(`/api/work-orders/${theirs.id}`).set(tech.auth);
    const foreignHistory = await api().get(`/api/work-orders/${theirs.id}/history`).set(tech.auth);

    expect(list.body.total).toBe(1);
    expect(list.body.items[0].id).toBe(mine.id);
    expect(foreign.status).toBe(404);
    expect(foreignHistory.status).toBe(404);
  });

  test('a technician cannot act on a work order assigned to someone else', async () => {
    const { dispatcher, equipment } = await scenario();
    const owner = await loginAs('TECHNICIAN');
    const intruder = await loginAs('TECHNICIAN');
    const order = await createOrder(dispatcher, equipment);
    const assigned = await runActions(order, [[dispatcher, 'assign', { technicianId: owner.user.id }]]);

    const res = await act(intruder, assigned, 'accept');

    expect(res.status).toBe(404);
  });
});

describe('optimistic locking', () => {
  test('a change based on an old version is rejected and returns the current state', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    await api()
      .patch(`/api/work-orders/${order.id}`)
      .set(dispatcher.auth)
      .send({ version: 1, priority: 'CRITICAL' });

    const stale = await api()
      .patch(`/api/work-orders/${order.id}`)
      .set(dispatcher.auth)
      .send({ version: 1, priority: 'LOW' });
    const current = await api().get(`/api/work-orders/${order.id}`).set(dispatcher.auth);

    expect(stale.status).toBe(409);
    expect(stale.body.error.code).toBe('VERSION_CONFLICT');
    expect(stale.body.error.details.current).toMatchObject({ version: 2, priority: 'CRITICAL' });
    expect(current.body.priority).toBe('CRITICAL');
  });

  test('of two parallel changes from the same version only one wins', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);

    const results = await Promise.all(
      ['LOW', 'CRITICAL'].map((priority) =>
        api().patch(`/api/work-orders/${order.id}`).set(dispatcher.auth).send({ version: 1, priority }),
      ),
    );

    expect(results.map((r) => r.status).sort()).toEqual([200, 409]);
  });

  test('a comment does not change the version but is visible to sync', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    const before = new Date().toISOString();

    const comment = await api()
      .post(`/api/work-orders/${order.id}/comments`)
      .set(dispatcher.auth)
      .send({ text: 'Client asks to come after 14:00' });
    const changed = await api()
      .get(`/api/work-orders?updatedSince=${encodeURIComponent(before)}`)
      .set(dispatcher.auth);

    expect(comment.status).toBe(201);
    expect(changed.body.items.map((o) => o.id)).toEqual([order.id]);
    expect(changed.body.items[0].version).toBe(1);
  });
});

describe('idempotency', () => {
  const key = (suffix) => ({ 'Idempotency-Key': `test-key-${suffix}` });

  test('repeating a create with the same key returns the first result and creates nothing new', async () => {
    const { dispatcher, equipment } = await scenario();
    const body = { equipmentId: equipment.id, problemDescription: 'Leak', faultCategory: 'OTHER' };

    const first = await api().post('/api/work-orders').set(dispatcher.auth).set(key('create')).send(body);
    const second = await api().post('/api/work-orders').set(dispatcher.auth).set(key('create')).send(body);
    const list = await api().get('/api/work-orders').set(dispatcher.auth);

    expect(first.status).toBe(201);
    expect(second.status).toBe(201);
    expect(second.headers['idempotent-replayed']).toBe('true');
    expect(second.body.id).toBe(first.body.id);
    expect(list.body.total).toBe(1);
  });

  test('a repeated status change is not applied twice', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    const assigned = await runActions(order, [[dispatcher, 'assign', { technicianId: tech.user.id }]]);

    const first = await act(tech, assigned, 'accept').set(key('accept'));
    const retry = await act(tech, assigned, 'accept').set(key('accept'));
    const history = await api().get(`/api/work-orders/${order.id}/history`).set(dispatcher.auth);

    expect(first.status).toBe(200);
    expect(retry.status).toBe(200);
    expect(retry.body).toEqual(first.body);
    expect(history.body.filter((h) => h.action === 'ACCEPTED')).toHaveLength(1);
  });

  test('parallel requests with the same key run the operation once', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    const assigned = await runActions(order, [[dispatcher, 'assign', { technicianId: tech.user.id }]]);

    const results = await Promise.all([
      act(tech, assigned, 'accept').set(key('parallel')),
      act(tech, assigned, 'accept').set(key('parallel')),
    ]);

    expect(results.map((r) => r.status)).toEqual([200, 200]);
    expect(results[0].body.version).toBe(results[1].body.version);
  });

  test('a key reused for a different request is rejected', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);
    await api().post(`/api/work-orders/${order.id}/comments`).set(dispatcher.auth).set(key('reuse')).send({ text: 'a' });

    const res = await api().post('/api/work-orders').set(dispatcher.auth).set(key('reuse')).send({
      equipmentId: equipment.id,
      problemDescription: 'Other problem',
      faultCategory: 'OTHER',
    });

    expect(res.status).toBe(422);
    expect(res.body.error.code).toBe('IDEMPOTENCY_KEY_REUSED');
  });

  test('a malformed key is rejected', async () => {
    const { dispatcher, equipment } = await scenario();
    const order = await createOrder(dispatcher, equipment);

    const res = await api()
      .post(`/api/work-orders/${order.id}/comments`)
      .set(dispatcher.auth)
      .set({ 'Idempotency-Key': 'bad key!' })
      .send({ text: 'a' });

    expect(res.status).toBe(400);
  });
});

describe('listing', () => {
  test('filters by several statuses and sorts by priority', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const low = await createOrder(dispatcher, equipment, { priority: 'LOW' });
    const critical = await createOrder(dispatcher, equipment, { priority: 'CRITICAL' });
    const cancelled = await createOrder(dispatcher, equipment);
    await runActions(low, [[dispatcher, 'assign', { technicianId: tech.user.id }]]);
    await runActions(cancelled, [[dispatcher, 'cancel']]);

    const res = await api()
      .get('/api/work-orders?status=NEW&status=ASSIGNED&sort=priority&order=desc')
      .set(dispatcher.auth);

    expect(res.status).toBe(200);
    expect(res.body.items.map((o) => o.id)).toEqual([critical.id, low.id]);
  });
});

describe('equipment history', () => {
  test('shows active work orders and leaves out cancelled ones', async () => {
    const { dispatcher, tech, equipment } = await scenario();
    const active = await createOrder(dispatcher, equipment);
    const cancelled = await createOrder(dispatcher, equipment);
    await runActions(cancelled, [[dispatcher, 'cancel']]);

    const res = await api().get(`/api/equipment/${equipment.id}/history`).set(tech.auth);

    expect(res.status).toBe(200);
    expect(res.body.equipment.id).toBe(equipment.id);
    expect(res.body.activeWorkOrders.map((o) => o.id)).toEqual([active.id]);
    expect(res.body.completedWorkOrders).toEqual([]);
  });
});
