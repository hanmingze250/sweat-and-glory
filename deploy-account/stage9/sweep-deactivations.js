/** 注销到期清扫：清算全部已过冷静期仍挂 deactivating 的账号（删权益/手机号/令牌/设备、订单脱钩、墓碑化）。
 * 由服务器 systemd timer 每日调用：DATABASE_URL=... tsx scripts/sweep-deactivations.ts
 */
import { makePool } from '../src/db.js';
import { finalizeAllDueDeactivations } from '../src/lib/users.js';
const url = process.env.DATABASE_URL;
if (!url)
    throw new Error('missing DATABASE_URL');
const pool = makePool(url);
try {
    const n = await finalizeAllDueDeactivations(pool);
    console.log(`sweep-deactivations: finalized ${n} account(s)`);
}
finally {
    await pool.end();
}
