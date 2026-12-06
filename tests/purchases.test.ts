import { beforeEach, describe, expect, it } from 'vitest';
import { api, makeProduct, makeUser, resetDb } from './helpers';

beforeEach(resetDb);

describe('purchases', () => {
  it('customer buys and stock goes down', async () => {
    const admin = await makeUser('ADMIN');
    const customer = await makeUser('CUSTOMER');
    const product = await makeProduct(admin.auth, 5);

    const res = await api().post('/purchases').set(customer.auth).send({ productId: product.id, quantity: 2 });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ productId: product.id, quantity: 2, userId: customer.user.id });

    const after = await api().get(`/products/${product.id}`).set(customer.auth);
    expect(after.body.quantityAvailable).toBe(3);
  });

  it('admins cannot buy', async () => {
    const admin = await makeUser('ADMIN');
    const product = await makeProduct(admin.auth, 5);
    const res = await api().post('/purchases').set(admin.auth).send({ productId: product.id, quantity: 1 });
    expect(res.status).toBe(403);
  });

  it('refuses to oversell and changes nothing', async () => {
    const admin = await makeUser('ADMIN');
    const customer = await makeUser('CUSTOMER');
    const product = await makeProduct(admin.auth, 2);

    const res = await api().post('/purchases').set(customer.auth).send({ productId: product.id, quantity: 3 });
    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INSUFFICIENT_STOCK');
    expect((await api().get(`/products/${product.id}`).set(customer.auth)).body.quantityAvailable).toBe(2);
    expect((await api().get('/purchases').set(customer.auth)).body).toHaveLength(0);
  });

  it('never oversells under concurrent purchases', async () => {
    const admin = await makeUser('ADMIN');
    const customer = await makeUser('CUSTOMER');
    const product = await makeProduct(admin.auth, 5);

    const results = await Promise.all(
      Array.from({ length: 25 }, () =>
        api().post('/purchases').set(customer.auth).send({ productId: product.id, quantity: 1 }),
      ),
    );
    expect(results.filter((r) => r.status === 201)).toHaveLength(5);
    expect(results.filter((r) => r.status === 409)).toHaveLength(20);
    expect((await api().get(`/products/${product.id}`).set(admin.auth)).body.quantityAvailable).toBe(0);
  });

  it('returns 404 for an unknown product and 400 for a bad quantity', async () => {
    const customer = await makeUser('CUSTOMER');
    expect((await api().post('/purchases').set(customer.auth).send({ productId: 999, quantity: 1 })).status).toBe(404);
    expect((await api().post('/purchases').set(customer.auth).send({ productId: 1, quantity: 0 })).status).toBe(400);
  });

  it('customers see only their purchases; admins see all', async () => {
    const admin = await makeUser('ADMIN');
    const alice = await makeUser('CUSTOMER');
    const bob = await makeUser('CUSTOMER');
    const product = await makeProduct(admin.auth, 10);
    await api().post('/purchases').set(alice.auth).send({ productId: product.id, quantity: 1 });
    await api().post('/purchases').set(bob.auth).send({ productId: product.id, quantity: 2 });

    const mine = await api().get('/purchases').set(alice.auth);
    expect(mine.body).toHaveLength(1);
    expect(mine.body[0].userId).toBe(alice.user.id);
    expect((await api().get('/purchases').set(admin.auth)).body).toHaveLength(2);
  });
});
