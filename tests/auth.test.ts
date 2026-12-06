import { beforeEach, describe, expect, it } from 'vitest';
import { api, makeUser, resetDb } from './helpers';

beforeEach(resetDb);

describe('auth', () => {
  it('registers a customer and never an admin', async () => {
    const res = await api()
      .post('/auth/register')
      .send({ name: 'Ann', email: 'Ann@Example.com', password: 'password123', role: 'ADMIN' });
    expect(res.status).toBe(201);
    expect(res.body.token).toBeTypeOf('string');
    expect(res.body.user).toMatchObject({ email: 'ann@example.com', role: 'CUSTOMER' });
    expect(res.body.user.passwordHash).toBeUndefined();
  });

  it('rejects a duplicate email', async () => {
    const body = { name: 'Ann', email: 'ann@example.com', password: 'password123' };
    await api().post('/auth/register').send(body);
    const res = await api().post('/auth/register').send(body);
    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('EMAIL_TAKEN');
  });

  it('validates input', async () => {
    const res = await api().post('/auth/register').send({ name: '', email: 'nope', password: 'short' });
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe('BAD_REQUEST');
  });

  it('logs in with the right password only', async () => {
    const { user } = await makeUser('ADMIN');
    const ok = await api().post('/auth/login').send({ email: user.email, password: 'password123' });
    expect(ok.status).toBe(200);
    expect(ok.body.user.role).toBe('ADMIN');
    const bad = await api().post('/auth/login').send({ email: user.email, password: 'wrong-password' });
    expect(bad.status).toBe(401);
  });

  it('rejects missing and invalid tokens', async () => {
    expect((await api().get('/products')).status).toBe(401);
    expect((await api().get('/products').set('Authorization', 'Bearer junk')).status).toBe(401);
  });
});
