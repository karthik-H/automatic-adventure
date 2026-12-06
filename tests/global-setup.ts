import { execSync } from 'node:child_process';
import { rmSync } from 'node:fs';
import { resolve } from 'node:path';

// Tests use their own throwaway SQLite file (prisma/test.db), never the dev database.
// Start each run from an empty file, then apply the migrations to it.
export default function setup() {
  for (const suffix of ['', '-journal']) {
    rmSync(resolve(__dirname, '../prisma/test.db' + suffix), { force: true });
  }
  execSync('npx prisma migrate deploy', {
    env: { ...process.env, DATABASE_URL: 'file:./test.db' },
    stdio: 'pipe',
  });
}
