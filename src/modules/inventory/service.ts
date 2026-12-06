import type { Prisma } from '@prisma/client';
import { prisma } from '../../db';
import { conflict, notFound } from '../../errors';
import { getProduct } from '../products/service';

export async function restock(productId: number, quantity: number) {
  await getProduct(productId);
  await prisma.inventory.upsert({
    where: { productId },
    create: { productId, quantityAvailable: quantity },
    update: { quantityAvailable: { increment: quantity } },
  });
  return getProduct(productId);
}

/**
 * Takes `quantity` units out of stock in a single conditional update, so two
 * buyers can never both take the last unit. Must run inside a transaction.
 */
export async function decrementStock(tx: Prisma.TransactionClient, productId: number, quantity: number) {
  const { count } = await tx.inventory.updateMany({
    where: { productId, quantityAvailable: { gte: quantity } },
    data: { quantityAvailable: { decrement: quantity } },
  });
  if (count === 1) return;
  const exists = await tx.product.findUnique({ where: { id: productId }, select: { id: true } });
  if (!exists) throw notFound(`Product ${productId} not found`);
  throw conflict('INSUFFICIENT_STOCK', 'Not enough stock for this purchase');
}
