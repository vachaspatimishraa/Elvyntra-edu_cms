import { createApp } from './app.js';
import { assertProductionConfig, env } from './config/env.js';
import { getPlatformBrand } from './config/platform.js';
import { closeDb, getDbEngineKind, initDatabase } from './db/connection.js';
import { runMigrations } from './db/migrate.js';
import { ensureDefaultAdminAccount, seedDatabase } from './db/seed.js';

async function bootstrap(): Promise<void> {
  assertProductionConfig();
  await initDatabase();
  await runMigrations();

  if (process.env.SEED_DEMO_DATA === 'true') {
    await seedDatabase();
  } else {
    await ensureDefaultAdminAccount();
  }

  const app = createApp();
  const brand = getPlatformBrand();

  const server = app.listen(env.port, '0.0.0.0', () => {
    console.log(`${brand.appName} API (${getDbEngineKind()}) listening on http://localhost:${env.port}`);
  });

  function shutdown(signal: string) {
    console.log(`${signal} received, shutting down gracefully...`);
    server.close(async () => {
      await closeDb();
      process.exit(0);
    });
  }

  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));
}

bootstrap().catch(async (err) => {
  console.error('Failed to start server:', err);
  await closeDb().catch(() => undefined);
  process.exit(1);
});
