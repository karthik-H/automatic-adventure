import { z } from 'zod';
import { quantitySchema } from '../inventory/schemas';

export const purchaseSchema = z.object({
  productId: z.number().int().positive(),
  quantity: quantitySchema,
});
