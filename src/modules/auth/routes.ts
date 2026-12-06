import { Router } from 'express';
import { validateBody } from '../../middleware/validate';
import { loginSchema, registerSchema } from './schemas';
import * as auth from './service';

export const authRouter = Router();

authRouter.post('/register', validateBody(registerSchema), async (req, res) => {
  res.status(201).json(await auth.register(req.body));
});

authRouter.post('/login', validateBody(loginSchema), async (req, res) => {
  res.json(await auth.login(req.body));
});
