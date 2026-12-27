import { randomUUID } from 'node:crypto';
import { sha256hex, newToken } from './crypto.js';
import { signAccessToken } from './tokens.js';
import { audit } from './audit.js';
export async function getUserById(pool, userId) {
    const r = await pool.query('SELECT * FROM users WHERE user_id=$1', [userId]);
    return r.rows[0] ?? null;
}
export async function getUserByName(pool, lower) {
    const r = await pool.query('SELECT * FROM users WHERE account_name_lower=$1', [lower]);
    return r.rows[0] ?? null;
}
/** 冷静期到期则就地完成注销：清账号名/密码/手机号/权益，订单脱钩留存，users 只留匿名墓碑。 */
export async function finalizeDeactivationIfDue(pool, user) {
    if (user.status !== 'deactivating' || !user.deactivate_at || user.deactivate_at.getTime() > Date.now())
        return false;
    const client = await pool.connect();
    try {
        await client.query('BEGIN');
        await client.query('DELETE FROM user_phones WHERE user_id=$1', [user.user_id]);
        await client.query('DELETE FROM refresh_tokens WHERE user_id=$1', [user.user_id]);
        await client.query('DELETE FROM devices WHERE user_id=$1', [user.user_id]);
        await client.query('DELETE FROM entitlements WHERE user_id=$1', [user.user_id]);
        await client.query("UPDATE orders SET decoupled_at=now(), user_id=NULL WHERE user_id=$1", [user.user_id]);
        await client.query(`UPDATE users SET status='deactivated', account_name='(deactivated)', account_name_lower=$2,
       password_hash='', deactivate_at=NULL, updated_at=now() WHERE user_id=$1`, [user.user_id, `deactivated:${user.user_id}`]);
        await client.query('COMMIT');
    }
    catch (e) {
        await client.query('ROLLBACK');
        throw e;
    }
    finally {
        client.release();
    }
    await audit(pool, { userId: user.user_id, actor: 'system', action: 'account.deactivated' });
    return true;
}
/** 每日清扫：把全部已到期仍挂在 deactivating 的账号就地清算，返回清算个数。 */
export async function finalizeAllDueDeactivations(pool) {
    const r = await pool.query(`SELECT * FROM users WHERE status='deactivating' AND deactivate_at <= now()`);
    let n = 0;
    for (const row of r.rows) {
        if (await finalizeDeactivationIfDue(pool, row))
            n++;
    }
    return n;
}
export async function registerDevice(pool, cfg, userId, project, deviceId) {
    await pool.query(`INSERT INTO devices(user_id, project, device_id) VALUES ($1,$2,$3)
     ON CONFLICT (user_id, project, device_id) DO UPDATE SET last_seen_at=now()`, [userId, project, deviceId]);
    const c = await pool.query('SELECT count(*)::int AS n FROM devices WHERE user_id=$1 AND project=$2', [userId, project]);
    if (c.rows[0].n > cfg.maxDevicesPerProject) {
        const oldest = await pool.query('SELECT device_id FROM devices WHERE user_id=$1 AND project=$2 ORDER BY last_seen_at ASC LIMIT 1', [userId, project]);
        const evicted = oldest.rows[0].device_id;
        await pool.query('DELETE FROM devices WHERE user_id=$1 AND project=$2 AND device_id=$3', [userId, project, evicted]);
        await pool.query('UPDATE refresh_tokens SET revoked_at=now() WHERE user_id=$1 AND project=$2 AND device_id=$3 AND revoked_at IS NULL', [userId, project, evicted]);
        await audit(pool, { userId, actor: 'system', action: 'device.evicted', project, detail: { deviceId: evicted } });
    }
}
export async function issueTokens(pool, cfg, userId, opts = {}) {
    const refreshToken = newToken();
    await pool.query('INSERT INTO refresh_tokens(id, user_id, family_id, token_hash, project, device_id, expires_at) VALUES ($1,$2,$3,$4,$5,$6, now() + ($7 || \' seconds\')::interval)', [randomUUID(), userId, opts.familyId ?? randomUUID(), sha256hex(refreshToken), opts.project ?? null, opts.deviceId ?? null, String(cfg.refreshTokenTtlSec)]);
    return { accessToken: await signAccessToken(cfg, userId), refreshToken, expiresIn: cfg.accessTokenTtlSec };
}
