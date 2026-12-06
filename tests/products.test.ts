import { beforeEach, describe, expect, it } from 'vitest';
import { api, makeProduct, makeUser, resetDb } from './helpers';

beforeEach(resetDb);

describe('products and inventory', () => {
  it('admin creates a product that starts with 0 stock', async () => {
    const admin = await makeUser('ADMIN');
    const res = await api().post('/products').set(admin.auth).send({ name: 'Mug', description: 'A mug' });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ name: 'Mug', description: 'A mug', quantityAvailable: 0 });
  });

  it('customers can read but not change products', async () => {
    const admin = await makeUser('ADMIN');
    const customer = await makeUser('CUSTOMER');
    const product = await makeProduct(admin.auth, 5);

    const list = await api().get('/products').set(customer.auth);
    expect(list.status).toBe(200);
    expect(list.body).toHaveLength(1);
    const one = await api().get(`/products/${product.id}`).set(customer.auth);
    expect(one.body.quantityAvailable).toBe(5);

    expect((await api().post('/products').set(customer.auth).send({ name: 'X', description: '' })).status).toBe(403);
    expect((await api().patch(`/products/${product.id}`).set(customer.auth).send({ name: 'X' })).status).toBe(403);
    expect((await api().delete(`/products/${product.id}`).set(customer.auth)).status).toBe(403);
    expect((await api().post(`/products/${product.id}/restock`).set(customer.auth).send({ quantity: 1 })).status).toBe(403);
  });

  it('admin restocks, adding to the current quantity', async () => {
    const admin = await makeUser('ADMIN');
    const product = await makeProduct(admin.auth, 3);
    const res = await api().post(`/products/${product.id}/restock`).set(admin.auth).send({ quantity: 4 });
    expect(res.status).toBe(200);
    expect(res.body.quantityAvailable).toBe(7);
  });

  it('rejects non-positive or fractional restock quantities', async () => {
    const admin = await makeUser('ADMIN');
    const product = await makeProduct(admin.auth);
    for (const quantity of [0, -2, 1.5, '3']) {
      const res = await api().post(`/products/${product.id}/restock`).set(admin.auth).send({ quantity });
      expect(res.status).toBe(400);
    }
  });

  it('admin updates and deletes a product', async () => {
    const admin = await makeUser('ADMIN');
    const product = await makeProduct(admin.auth);
    const upd = await api().patch(`/products/${product.id}`).set(admin.auth).send({ description: 'Big mug' });
    expect(upd.body).toMatchObject({ name: 'Mug', description: 'Big mug' });
    expect((await api().patch(`/products/${product.id}`).set(admin.auth).send({})).status).toBe(400);
    expect((await api().delete(`/products/${product.id}`).set(admin.auth)).status).toBe(204);
    expect((await api().get(`/products/${product.id}`).set(admin.auth)).status).toBe(404);
  });

  it('blocks deleting a product that has purchases', async () => {
    const admin = await makeUser('ADMIN');
    const customer = await makeUser('CUSTOMER');
    const product = await makeProduct(admin.auth, 2);
    await api().post('/purchases').set(customer.auth).send({ productId: product.id, quantity: 1 });
    const res = await api().delete(`/products/${product.id}`).set(admin.auth);
    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('PRODUCT_HAS_PURCHASES');
  });

  it('returns 404 for unknown products and 400 for bad ids', async () => {
    const admin = await makeUser('ADMIN');
    expect((await api().get('/products/999').set(admin.auth)).status).toBe(404);
    expect((await api().post('/products/999/restock').set(admin.auth).send({ quantity: 1 })).status).toBe(404);
    expect((await api().get('/products/abc').set(admin.auth)).status).toBe(400);
  });
});
