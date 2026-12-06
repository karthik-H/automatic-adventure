import request from 'supertest';
import { createApp } from '../src/app';
import { prisma } from '../src/db';
import { createUser } from '../src/modules/auth/service';
import { signToken } from '../src/middleware/auth';

export const app = createApp();
export const api = () => request(app);

export async function resetDb() {
  await prisma.purchase.deleteMany();
  await prisma.inventory.deleteMany();
  await prisma.product.deleteMany();
  await prisma.user.deleteMany();
}

let counter = 0;
export async function makeUser(role: 'CUSTOMER' | 'ADMIN') {
  counter += 1;
  const user = await createUser({
    name: `${role} ${counter}`,
    email: `${role.toLowerCase()}${counter}@test.dev`,
    password: 'password123',
    role,
  });
  return { user, auth: { Authorization: `Bearer ${signToken({ id: user.id, role })}` } };
}

export async function makeProduct(adminAuth: Record<string, string>, quantity = 0) {
  const res = await api().post('/products').set(adminAuth).send({ name: 'Mug', description: 'A mug' });
  if (quantity > 0) {
    await api().post(`/products/${res.body.id}/restock`).set(adminAuth).send({ quantity });
  }
  return res.body as { id: number };
}
