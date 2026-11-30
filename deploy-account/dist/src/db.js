import { Pool } from 'pg';
import { readFileSync, readdirSync, existsSync } from 'node:fs';
export function makePool(databaseUrl) {
    return new Pool({ connectionString: databaseUrl, max: 10 });
}
/** 兼容 src/（tsx 直跑）与 dist/src/（编译后）两种布局，向上找资源目录。 */
export function findAssetDir(name) {
    let base = new URL('.', import.meta.url);
    for (let i = 0; i < 5; i++) {
        const candidate = new URL(`${name}/`, base);
        if (existsSync(candidate))
            return candidate;
        base = new URL('..', base);
    }
    throw new Error(`asset dir not found: ${name}`);
}
export async function runMigrations(pool) {
    const dir = findAssetDir('migrations');
    const files = readdirSync(dir).filter((f) => f.endsWith('.sql')).sort();
    for (const f of files) {
        const sql = readFileSync(new URL(f, dir), 'utf8');
        await pool.query(sql);
    }
}
