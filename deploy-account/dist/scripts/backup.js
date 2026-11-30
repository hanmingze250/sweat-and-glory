import { Client } from 'pg';
import { mkdirSync, writeFileSync } from 'node:fs';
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
import { createHash } from 'node:crypto';
/**
 * 逻辑备份：全表 JSON 快照 + 订单账本 JSONL 单独导出 + SHA-256 清单。
 * 服务器侧另有 pg_dump 定时任务（deploy/backup.sh）；本脚本产出的是可移植恢复源，
 * restore-drill.ts 用它做恢复演练。OSS 第二存储同步见 deploy/backup.sh 的 ossutil 段（待建桶后启用）。
 */
const url = process.env.DATABASE_URL;
if (!url)
    throw new Error('missing DATABASE_URL');
const stamp = new Date().toISOString().replace(/[:.]/g, '-');
const outDir = join(projectRoot(), 'backups', stamp);
mkdirSync(outDir, { recursive: true });
const TABLES = ['projects', 'users', 'user_phones', 'products', 'orders', 'order_events', 'entitlements', 'devices', 'refresh_tokens', 'audit_logs'];
const client = new Client({ connectionString: url });
await client.connect();
const manifest = {};
for (const t of TABLES) {
    const r = await client.query(`SELECT * FROM ${t}`);
    const content = JSON.stringify(r.rows, null, 0);
    writeFileSync(join(outDir, `${t}.json`), content);
    manifest[t] = { rows: r.rows.length, sha256: createHash('sha256').update(content).digest('hex') };
}
const orders = await client.query('SELECT * FROM orders ORDER BY created_at');
const jsonl = orders.rows.map((o) => JSON.stringify(o)).join('\n') + '\n';
writeFileSync(join(outDir, 'orders-ledger.jsonl'), jsonl);
manifest['orders-ledger.jsonl'] = { rows: orders.rows.length, sha256: createHash('sha256').update(jsonl).digest('hex') };
writeFileSync(join(outDir, 'manifest.json'), JSON.stringify({ createdAt: new Date().toISOString(), tables: manifest }, null, 2));
await client.end();
console.log(`backup written: backups/${stamp}/ tables=${Object.keys(manifest).length}`);
