import type { Inventory, Product } from '@prisma/client';
import { prisma } from '../../db';
import { conflict, notFound } from '../../errors';

type ProductWithInventory = Product & { inventory: Inventory | null };

export function toProductView(p: ProductWithInventory) {
  return {
    id: p.id,
    name: p.name,
    description: p.description,
    quantityAvailable: p.inventory?.quantityAvailable ?? 0,
    createdAt: p.createdAt,
    updatedAt: p.updatedAt,
  };
}

export async function listProducts() {
  const products = await prisma.product.findMany({ include: { inventory: true }, orderBy: { id: 'asc' } });
  return products.map(toProductView);
}

export async function getProduct(id: number) {
  const product = await prisma.product.findUnique({ where: { id }, include: { inventory: true } });
  if (!product) throw notFound(`Product ${id} not found`);
  return toProductView(product);
}

export async function createProduct(input: { name: string; description: string }) {
  // Every product gets an inventory row that starts at 0; admins restock it.
  const product = await prisma.product.create({
    data: { ...input, inventory: { create: { quantityAvailable: 0 } } },
    include: { inventory: true },
  });
  return toProductView(product);
}

export async function updateProduct(id: number, input: { name?: string; description?: string }) {
  await getProduct(id);
  const product = await prisma.product.update({ where: { id }, data: input, include: { inventory: true } });
  return toProductView(product);
}

export async function deleteProduct(id: number) {
  await getProduct(id);
  const purchases = await prisma.purchase.count({ where: { productId: id } });
  if (purchases > 0) {
    throw conflict('PRODUCT_HAS_PURCHASES', 'This product has purchases and cannot be deleted');
  }
  await prisma.product.delete({ where: { id } });
}
