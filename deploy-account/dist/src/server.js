import { loadConfigFromEnv, loadDotEnv } from './config.js';
import { makePool, runMigrations } from './db.js';
import { buildApp } from './app.js';
loadDotEnv();
const cfg = loadConfigFromEnv();
const pool = makePool(cfg.databaseUrl);
await runMigrations(pool);
const app = await buildApp(pool, cfg);
await app.listen({ port: cfg.port, host: cfg.host });
