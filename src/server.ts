import { createApp } from './app';
import { config } from './config';
import { prisma } from './db';

// Fail fast at startup if the secret is missing.
void config.jwtSecret;

const server = createApp().listen(config.port, () => {
  console.log(`API listening on http://localhost:${config.port}`);
});

async function shutdown() {
  server.close();
  await prisma.$disconnect();
  process.exit(0);
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
