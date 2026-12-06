import bcrypt from 'bcryptjs';
import { Prisma, type User } from '@prisma/client';
import { prisma } from '../../db';
import { conflict, unauthorized } from '../../errors';
import { signToken } from '../../middleware/auth';
import type { Role } from '../../types';

export function publicUser(user: User) {
  return { id: user.id, name: user.name, email: user.email, role: user.role as Role, createdAt: user.createdAt };
}

export async function createUser(input: { name: string; email: string; password: string; role: Role }) {
  const passwordHash = await bcrypt.hash(input.password, 10);
  try {
    return await prisma.user.create({
      data: { name: input.name, email: input.email, passwordHash, role: input.role },
    });
  } catch (err) {
    if (err instanceof Prisma.PrismaClientKnownRequestError && err.code === 'P2002') {
      throw conflict('EMAIL_TAKEN', 'An account with this email already exists');
    }
    throw err;
  }
}

export async function register(input: { name: string; email: string; password: string }) {
  // Public sign-up always creates customers; admins come from the seed script.
  const user = await createUser({ ...input, role: 'CUSTOMER' });
  return { token: signToken({ id: user.id, role: 'CUSTOMER' }), user: publicUser(user) };
}

export async function login(input: { email: string; password: string }) {
  const user = await prisma.user.findUnique({ where: { email: input.email } });
  if (!user || !(await bcrypt.compare(input.password, user.passwordHash))) {
    throw unauthorized('Invalid email or password');
  }
  return { token: signToken({ id: user.id, role: user.role as Role }), user: publicUser(user) };
}
