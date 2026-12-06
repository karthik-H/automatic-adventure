import express from 'express';
import './types';
import { errorHandler, notFoundHandler } from './middleware/error';
import { authRouter } from './modules/auth/routes';
import { productsRouter } from './modules/products/routes';
import { purchasesRouter } from './modules/purchases/routes';

export function createApp() {
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '100kb' }));

  app.get('/health', (_req, res) => {
    res.json({ status: 'ok' });
  });

  app.use('/auth', authRouter);
  app.use('/products', productsRouter);
  app.use('/purchases', purchasesRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
