import { loadConfigFromEnv, loadDotEnv } from './config.js';
import { makePool, runMigrations } from './db.js';
loadDotEnv();
const cfg = loadConfigFromEnv();
const pool = makePool(cfg.databaseUrl);
await runMigrations(pool);
await pool.end();
console.log('migrations ok');
