import { z } from 'zod';

export const quantitySchema = z.number().int().positive().max(1_000_000);

export const restockSchema = z.object({ quantity: quantitySchema });
