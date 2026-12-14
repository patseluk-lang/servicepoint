import { PASSWORD, api, createUser, disconnect, loginAs, resetDatabase } from './helpers.js';

beforeEach(resetDatabase);
afterAll(disconnect);

describe('POST /api/auth/login', () => {
  test('returns tokens and the user without the password hash', async () => {
    const user = await createUser('DISPATCHER');

    const res = await api().post('/api/auth/login').send({ email: user.email, password: PASSWORD });

    expect(res.status).toBe(200);
    expect(res.body.accessToken).toEqual(expect.any(String));
    expect(res.body.refreshToken).toEqual(expect.any(String));
    expect(res.body.user).toMatchObject({ id: user.id, role: 'DISPATCHER' });
    expect(res.body.user.passwordHash).toBeUndefined();
  });

  test('accepts the email in any letter case', async () => {
    const user = await createUser('TECHNICIAN');

    const res = await api()
      .post('/api/auth/login')
      .send({ email: user.email.toUpperCase(), password: PASSWORD });

    expect(res.status).toBe(200);
  });

  test('rejects a wrong password', async () => {
    const user = await createUser('ADMIN');

    const res = await api().post('/api/auth/login').send({ email: user.email, password: 'wrong-password' });

    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('INVALID_CREDENTIALS');
  });

  test('gives the same answer for an unknown email', async () => {
    const res = await api().post('/api/auth/login').send({ email: 'nobody@test.local', password: PASSWORD });

    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('INVALID_CREDENTIALS');
  });

  test('rejects a deactivated user', async () => {
    const user = await createUser('TECHNICIAN', { isActive: false });

    const res = await api().post('/api/auth/login').send({ email: user.email, password: PASSWORD });

    expect(res.status).toBe(401);
  });

  test('validates the request body', async () => {
    const res = await api().post('/api/auth/login').send({ email: 'not-an-email' });

    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe('VALIDATION_ERROR');
  });
});

describe('POST /api/auth/refresh', () => {
  test('issues a new pair and invalidates the old refresh token', async () => {
    const { refreshToken } = await loginAs('TECHNICIAN');

    const first = await api().post('/api/auth/refresh').send({ refreshToken });
    const reused = await api().post('/api/auth/refresh').send({ refreshToken });

    expect(first.status).toBe(200);
    expect(first.body.refreshToken).not.toBe(refreshToken);
    expect(reused.status).toBe(401);
    expect(reused.body.error.code).toBe('INVALID_REFRESH_TOKEN');
  });

  test('lets only one of two parallel requests use the same token', async () => {
    const { refreshToken } = await loginAs('TECHNICIAN');

    const results = await Promise.all([
      api().post('/api/auth/refresh').send({ refreshToken }),
      api().post('/api/auth/refresh').send({ refreshToken }),
    ]);

    const statuses = results.map((r) => r.status).sort();
    expect(statuses).toEqual([200, 401]);
  });

  test('rejects an unknown token', async () => {
    const res = await api().post('/api/auth/refresh').send({ refreshToken: 'unknown' });

    expect(res.status).toBe(401);
  });
});

describe('POST /api/auth/logout', () => {
  test('revokes the refresh token', async () => {
    const { refreshToken } = await loginAs('DISPATCHER');

    const logout = await api().post('/api/auth/logout').send({ refreshToken });
    const refresh = await api().post('/api/auth/refresh').send({ refreshToken });

    expect(logout.status).toBe(204);
    expect(refresh.status).toBe(401);
  });
});

describe('GET /api/me', () => {
  test('returns the current user', async () => {
    const { user, auth } = await loginAs('TECHNICIAN');

    const res = await api().get('/api/me').set(auth);

    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ id: user.id, email: user.email, role: 'TECHNICIAN' });
  });

  test('requires a token', async () => {
    const res = await api().get('/api/me');

    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('UNAUTHORIZED');
  });

  test('rejects a malformed token', async () => {
    const res = await api().get('/api/me').set({ Authorization: 'Bearer not-a-jwt' });

    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('INVALID_TOKEN');
  });
});
