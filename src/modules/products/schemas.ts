import { z } from 'zod';

export const createProductSchema = z.object({
  name: z.string().trim().min(1).max(200),
  description: z.string().trim().max(5000),
});

export const updateProductSchema = createProductSchema
  .partial()
  .refine((v) => v.name !== undefined || v.description !== undefined, {
    message: 'Provide name or description to update',
  });
