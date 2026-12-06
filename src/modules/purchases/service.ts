import { prisma } from '../../db';
import type { AuthUser } from '../../types';
import { decrementStock } from '../inventory/service';

export async function purchase(userId: number, input: { productId: number; quantity: number }) {
  return prisma.$transaction(async (tx) => {
    await decrementStock(tx, input.productId, input.quantity);
    return tx.purchase.create({ data: { userId, productId: input.productId, quantity: input.quantity } });
  }, { maxWait: 10_000, timeout: 5_000 });
}

export async function listPurchases(user: AuthUser) {
  return prisma.purchase.findMany({
    where: user.role === 'ADMIN' ? {} : { userId: user.id },
    orderBy: { id: 'desc' },
  });
}
