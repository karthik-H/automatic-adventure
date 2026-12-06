import { Router } from 'express';
import { requireAuth, requireRole } from '../../middleware/auth';
import { idParam, parse, validateBody } from '../../middleware/validate';
import { restockSchema } from '../inventory/schemas';
import * as inventory from '../inventory/service';
import { createProductSchema, updateProductSchema } from './schemas';
import * as products from './service';

export const productsRouter = Router();

productsRouter.use(requireAuth);

productsRouter.get('/', async (_req, res) => {
  res.json(await products.listProducts());
});

productsRouter.get('/:id', async (req, res) => {
  res.json(await products.getProduct(parse(idParam, req.params.id)));
});

productsRouter.post('/', requireRole('ADMIN'), validateBody(createProductSchema), async (req, res) => {
  res.status(201).json(await products.createProduct(req.body));
});

productsRouter.patch('/:id', requireRole('ADMIN'), validateBody(updateProductSchema), async (req, res) => {
  res.json(await products.updateProduct(parse(idParam, req.params.id), req.body));
});

productsRouter.delete('/:id', requireRole('ADMIN'), async (req, res) => {
  await products.deleteProduct(parse(idParam, req.params.id));
  res.status(204).end();
});

productsRouter.post('/:id/restock', requireRole('ADMIN'), validateBody(restockSchema), async (req, res) => {
  res.json(await inventory.restock(parse(idParam, req.params.id), req.body.quantity));
});
