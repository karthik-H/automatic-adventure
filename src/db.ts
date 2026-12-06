import { PrismaClient } from '@prisma/client';

/**
 * SQLite allows one writer at a time. With several pooled connections, concurrent
 * purchase transactions fight over the write lock and time out. One connection makes
 * Prisma queue them instead. Postgres URLs are left untouched.
 */
function databaseUrl(): string | undefined {
  const url = process.env.DATABASE_URL;
  if (!url?.startsWith('file:') || url.includes('connection_limit=')) return url;
  return url + (url.includes('?') ? '&' : '?') + 'connection_limit=1';
}

export const prisma = new PrismaClient({ datasourceUrl: databaseUrl() });
