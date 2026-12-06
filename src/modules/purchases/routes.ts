import { Router } from 'express';
import { requireAuth, requireRole } from '../../middleware/auth';
import { validateBody } from '../../middleware/validate';
import { purchaseSchema } from './schemas';
import * as purchases from './service';

export const purchasesRouter = Router();

purchasesRouter.use(requireAuth);

// Only customers can buy; admins get 403.
purchasesRouter.post('/', requireRole('CUSTOMER'), validateBody(purchaseSchema), async (req, res) => {
  res.status(201).json(await purchases.purchase(req.user!.id, req.body));
});

// Customers see their own purchases; admins see all of them.
purchasesRouter.get('/', async (req, res) => {
  res.json(await purchases.listPurchases(req.user!));
});
