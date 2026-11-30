import { Client } from 'pg';
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { existsSync as _exists } from 'node:fs';
/** 从脚本所在目录向上找到含 package.json 的工程根（兼容 scripts/ 与 dist/scripts/ 两种布局）。 */
function projectRoot() {
    let d = dirname(fileURLToPath(import.meta.url));
    while (!_exists(join(d, 'package.json'))) {
        const p = dirname(d);
        if (p === d)
            throw new Error('project root not found');
        d = p;
    }
    return d;
}
/**
 * 恢复演练：取 backups/ 最新一份 → 恢复进临时库 jiangruan_account_drill →
 * 按订单重建权益 → 与备份中的权益/订单计数核对 → 删临时库并打印演练记录。
 * 用法：DATABASE_URL=postgres://.../jiangruan_account ADMIN_DATABASE_URL=postgres://.../postgres tsx scripts/restore-drill.ts
 */
const adminUrl = process.env.ADMIN_DATABASE_URL;
const srcUrl = process.env.DATABASE_URL;
if (!adminUrl || !srcUrl)
    throw new Error('need DATABASE_URL and ADMIN_DATABASE_URL');
const backupsDir = join(projectRoot(), 'backups');
const latest = readdirSync(backupsDir).sort().at(-1);
if (!latest)
    throw new Error('no backup found');
const dir = join(backupsDir, latest);
const manifest = JSON.parse(readFileSync(join(dir, 'manifest.json'), 'utf8'));
const admin = new Client({ connectionString: adminUrl });
await admin.connect();
await admin.query('DROP DATABASE IF EXISTS jiangruan_account_drill');
await admin.query('CREATE DATABASE jiangruan_account_drill');
const appUser = new URL(srcUrl).username;
if (!/^[a-z_][a-z0-9_]*$/.test(appUser))
    throw new Error('unexpected app db user');
await admin.query(`ALTER DATABASE jiangruan_account_drill OWNER TO "${appUser}"`);
await admin.end();
const drillUrl = srcUrl.replace(/\/[^/]+$/, '/jiangruan_account_drill');
process.env.DATABASE_URL = drillUrl;
const { makePool, runMigrations } = await import('../src/db.js');
const pool = makePool(drillUrl);
await runMigrations(pool);
const ORDER = ['projects', 'users', 'user_phones', 'products', 'orders', 'order_events', 'entitlements', 'devices'];
for (const t of ORDER) {
    const rows = JSON.parse(readFileSync(join(dir, `${t}.json`), 'utf8'));
    for (const row of rows) {
        const cols = Object.keys(row);
        await pool.query(`INSERT INTO ${t}(${cols.join(',')}) VALUES (${cols.map((_, i) => `$${i + 1}`).join(',')}) ON CONFLICT DO NOTHING`, cols.map((c) => row[c]));
    }
}
// 按订单重建权益（源头 = orders 已支付记录）
const { rebuildAllEntitlements } = await import('../src/routes/commerce.js');
const projects = await pool.query('SELECT project FROM projects');
let rebuiltUsers = 0;
for (const p of projects.rows)
    rebuiltUsers += await rebuildAllEntitlements(pool, p.project);
const check = await pool.query(`SELECT (SELECT count(*)::int FROM orders) AS orders,
          (SELECT count(*)::int FROM orders WHERE status='paid') AS paid_orders,
          (SELECT count(*)::int FROM entitlements WHERE is_pro) AS pro_entitlements`);
const paidUsers = await pool.query(`SELECT count(DISTINCT user_id)::int AS n FROM orders WHERE status='paid' AND user_id IS NOT NULL`);
const ok = check.rows[0].orders === manifest.tables['orders'].rows && check.rows[0].pro_entitlements === paidUsers.rows[0].n;
console.log(JSON.stringify({
    drill: 'restore-from-backup + rebuild-entitlements',
    backup: latest, ...check.rows[0], distinctPaidUsers: paidUsers.rows[0].n, rebuiltUsers, result: ok ? 'PASS' : 'FAIL',
}, null, 2));
await pool.end();
const admin2 = new Client({ connectionString: adminUrl });
await admin2.connect();
await admin2.query('DROP DATABASE IF EXISTS jiangruan_account_drill');
await admin2.end();
if (!ok)
    process.exit(1);
