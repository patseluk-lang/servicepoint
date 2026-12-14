import { api, createUser, disconnect, loginAs, resetDatabase } from './helpers.js';

beforeEach(resetDatabase);
afterAll(disconnect);

const newUser = {
  email: 'new.tech@test.local',
  password: 'secret-password',
  fullName: 'New Technician',
  role: 'TECHNICIAN',
};

describe('access control', () => {
  test.each(['DISPATCHER', 'TECHNICIAN'])('%s cannot manage users', async (role) => {
    const { auth } = await loginAs(role);

    const list = await api().get('/api/users').set(auth);
    const create = await api().post('/api/users').set(auth).send(newUser);

    expect(list.status).toBe(403);
    expect(create.status).toBe(403);
  });
});

describe('GET /api/users', () => {
  test('paginates and filters by role', async () => {
    const { auth } = await loginAs('ADMIN');
    await createUser('TECHNICIAN');
    await createUser('TECHNICIAN');
    await createUser('TECHNICIAN');
    await createUser('DISPATCHER');

    const res = await api().get('/api/users?role=TECHNICIAN&pageSize=2').set(auth);

    expect(res.status).toBe(200);
    expect(res.body.total).toBe(3);
    expect(res.body.items).toHaveLength(2);
    expect(res.body.items.every((u) => u.role === 'TECHNICIAN')).toBe(true);
    expect(res.body.items[0].passwordHash).toBeUndefined();
  });

  test('rejects a page size above the limit', async () => {
    const { auth } = await loginAs('ADMIN');

    const res = await api().get('/api/users?pageSize=500').set(auth);

    expect(res.status).toBe(400);
  });
});

describe('POST /api/users', () => {
  test('creates a user that can log in', async () => {
    const { auth } = await loginAs('ADMIN');

    const created = await api().post('/api/users').set(auth).send(newUser);
    const login = await api()
      .post('/api/auth/login')
      .send({ email: newUser.email, password: newUser.password });

    expect(created.status).toBe(201);
    expect(created.body).toMatchObject({ email: newUser.email, role: 'TECHNICIAN', isActive: true });
    expect(login.status).toBe(200);
  });

  test('rejects a duplicate email regardless of letter case', async () => {
    const { auth } = await loginAs('ADMIN');
    await api().post('/api/users').set(auth).send(newUser);

    const res = await api()
      .post('/api/users')
      .set(auth)
      .send({ ...newUser, email: newUser.email.toUpperCase() });

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('EMAIL_TAKEN');
  });

  test('rejects unknown fields', async () => {
    const { auth } = await loginAs('ADMIN');

    const res = await api().post('/api/users').set(auth).send({ ...newUser, isAdmin: true });

    expect(res.status).toBe(400);
  });
});

describe('PATCH /api/users/:id', () => {
  test('deactivation blocks the user immediately', async () => {
    const { auth } = await loginAs('ADMIN');
    const tech = await loginAs('TECHNICIAN');

    const patch = await api().patch(`/api/users/${tech.user.id}`).set(auth).send({ isActive: false });
    const me = await api().get('/api/me').set(tech.auth);
    const refresh = await api().post('/api/auth/refresh').send({ refreshToken: tech.refreshToken });

    expect(patch.status).toBe(200);
    expect(me.status).toBe(401);
    expect(refresh.status).toBe(401);
  });

  test('a role change applies to the next request', async () => {
    const { auth } = await loginAs('ADMIN');
    const dispatcher = await loginAs('DISPATCHER');

    await api().patch(`/api/users/${dispatcher.user.id}`).set(auth).send({ role: 'ADMIN' });
    const res = await api().get('/api/users').set(dispatcher.auth);

    expect(res.status).toBe(200);
  });

  test('an admin cannot deactivate or demote themselves', async () => {
    const { user, auth } = await loginAs('ADMIN');

    const deactivate = await api().patch(`/api/users/${user.id}`).set(auth).send({ isActive: false });
    const demote = await api().patch(`/api/users/${user.id}`).set(auth).send({ role: 'TECHNICIAN' });

    expect(deactivate.status).toBe(409);
    expect(demote.status).toBe(409);
  });

  test('returns 404 for an unknown user', async () => {
    const { auth } = await loginAs('ADMIN');

    const res = await api()
      .patch('/api/users/00000000-0000-4000-8000-000000000000')
      .set(auth)
      .send({ fullName: 'Nobody' });

    expect(res.status).toBe(404);
  });
});
