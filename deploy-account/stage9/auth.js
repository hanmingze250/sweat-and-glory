import { randomUUID } from 'node:crypto';
import svgCaptcha from 'svg-captcha';
import { sha256hex, encryptPhone, phoneHash, maskPhone } from '../lib/crypto.js';
import { hashPassword, verifyPassword, checkPasswordStrength, ACCOUNT_NAME_RE, RESERVED_NAMES } from '../lib/password.js';
import { getUserByName, getUserById, finalizeDeactivationIfDue, registerDevice, issueTokens } from '../lib/users.js';
import { audit } from '../lib/audit.js';
export function err(reply, status, code, message, requestId) {
    return reply.code(status).send({ code, message, requestId });
}
const captchaBody = {
    type: 'object', required: ['captchaId', 'captchaAnswer'],
    properties: { captchaId: { type: 'string' }, captchaAnswer: { type: 'string' } },
};
async function consumeCaptcha(ctx, id, answer) {
    const r = await ctx.pool.query('SELECT * FROM captcha_challenges WHERE challenge_id=$1', [id]);
    const row = r.rows[0];
    if (!row || row.used_at || new Date(row.expires_at).getTime() < Date.now())
        return false;
    await ctx.pool.query('UPDATE captcha_challenges SET used_at=now() WHERE challenge_id=$1', [id]);
    return row.answer_hash === sha256hex(answer.trim().toLowerCase());
}
async function reverifyPassword(ctx, user, password) {
    return verifyPassword(user.password_hash, password);
}
export async function registerAuthRoutes(app, ctx) {
    const { pool, cfg } = ctx;
    const authRate = { config: { rateLimit: { max: 20, timeWindow: '1 minute' } } };
    app.get('/v1/captcha', async (req, reply) => {
        const cap = svgCaptcha.create({ size: 4, noise: 2, color: true, ignoreChars: '0o1ilI' });
        const id = randomUUID();
        await pool.query('INSERT INTO captcha_challenges(challenge_id, answer_hash, expires_at) VALUES ($1,$2, now() + ($3 || \' seconds\')::interval)', [id, sha256hex(cap.text.toLowerCase()), String(cfg.captchaTtlSec)]);
        return reply.send({ challengeId: id, svg: cap.data, expiresIn: cfg.captchaTtlSec });
    });
    app.post('/v1/auth/register', { ...authRate, schema: { body: {
                type: 'object', required: ['accountName', 'password', 'captchaId', 'captchaAnswer'],
                properties: {
                    accountName: { type: 'string' }, password: { type: 'string' },
                    captchaId: { type: 'string' }, captchaAnswer: { type: 'string' },
                    project: { type: 'string' }, deviceId: { type: 'string' },
                }
            } } }, async (req, reply) => {
        const b = req.body;
        if (!(await consumeCaptcha(ctx, b.captchaId, b.captchaAnswer)))
            return err(reply, 400, 'CAPTCHA_INVALID', '图形验证码不正确或已过期', req.id);
        if (!ACCOUNT_NAME_RE.test(b.accountName ?? ''))
            return err(reply, 400, 'ACCOUNT_NAME_INVALID', '账号名须为 4–24 位、以字母开头、仅含字母数字下划线', req.id);
        const lower = b.accountName.toLowerCase();
        if (RESERVED_NAMES.has(lower))
            return err(reply, 400, 'ACCOUNT_NAME_RESERVED', '该账号名不可用', req.id);
        const weak = checkPasswordStrength(b.password ?? '', lower, cfg.weakPasswordDict);
        if (!weak.ok)
            return err(reply, 400, 'WEAK_PASSWORD', weak.reason, req.id);
        const existing = await getUserByName(pool, lower);
        if (existing) {
            // 同名账号若正处注销冷静期且已到期，先就地清算释放账号名，再判定占用
            await finalizeDeactivationIfDue(pool, existing);
            if (await getUserByName(pool, lower))
                return err(reply, 409, 'ACCOUNT_NAME_TAKEN', '该账号名已被注册', req.id);
        }
        const userId = randomUUID();
        await pool.query('INSERT INTO users(user_id, account_name, account_name_lower, password_hash) VALUES ($1,$2,$3,$4)', [userId, b.accountName, lower, await hashPassword(b.password)]);
        await audit(pool, { userId, actor: 'user', action: 'auth.register', ip: req.ip });
        if (b.project && b.deviceId)
            await registerDevice(pool, cfg, userId, b.project, b.deviceId);
        const tokens = await issueTokens(pool, cfg, userId, { project: b.project, deviceId: b.deviceId });
        return reply.code(201).send({ userId, accountName: b.accountName, ...tokens });
    });
    app.post('/v1/auth/login', { ...authRate, schema: { body: {
                type: 'object', required: ['accountName', 'password', 'captchaId', 'captchaAnswer'],
                properties: {
                    accountName: { type: 'string' }, password: { type: 'string' },
                    captchaId: { type: 'string' }, captchaAnswer: { type: 'string' },
                    project: { type: 'string' }, deviceId: { type: 'string' },
                }
            } } }, async (req, reply) => {
        const b = req.body;
        if (!(await consumeCaptcha(ctx, b.captchaId, b.captchaAnswer)))
            return err(reply, 400, 'CAPTCHA_INVALID', '图形验证码不正确或已过期', req.id);
        const user = await getUserByName(pool, (b.accountName ?? '').toLowerCase());
        if (!user)
            return err(reply, 401, 'INVALID_CREDENTIALS', '账号或密码不正确', req.id);
        if (await finalizeDeactivationIfDue(pool, user) || user.status === 'deactivated')
            return err(reply, 403, 'ACCOUNT_DEACTIVATED', '该账号已注销', req.id);
        if (user.locked_until && user.locked_until.getTime() > Date.now())
            return err(reply, 423, 'ACCOUNT_LOCKED', '登录失败次数过多，账号已临时锁定，请稍后再试', req.id);
        if (!(await verifyPassword(user.password_hash, b.password ?? ''))) {
            const failed = user.failed_count + 1;
            if (failed >= cfg.loginMaxFailures) {
                const lockCount = user.lock_count + 1;
                const minutes = Math.min(15 * 2 ** (lockCount - 1), 120);
                await pool.query(`UPDATE users SET failed_count=0, lock_count=$2, locked_until=now() + ($3 || ' minutes')::interval WHERE user_id=$1`, [user.user_id, lockCount, String(minutes)]);
                await audit(pool, { userId: user.user_id, actor: 'system', action: 'auth.locked', detail: { minutes }, ip: req.ip });
            }
            else {
                await pool.query('UPDATE users SET failed_count=$2 WHERE user_id=$1', [user.user_id, failed]);
            }
            await audit(pool, { userId: user.user_id, actor: 'user', action: 'auth.login_failed', ip: req.ip });
            return err(reply, 401, 'INVALID_CREDENTIALS', '账号或密码不正确', req.id);
        }
        await pool.query('UPDATE users SET failed_count=0 WHERE user_id=$1', [user.user_id]);
        await audit(pool, { userId: user.user_id, actor: 'user', action: 'auth.login', ip: req.ip });
        if (b.project && b.deviceId)
            await registerDevice(pool, cfg, user.user_id, b.project, b.deviceId);
        const tokens = await issueTokens(pool, cfg, user.user_id, { project: b.project, deviceId: b.deviceId });
        return reply.send({ userId: user.user_id, accountName: user.account_name, status: user.status, deactivationEffectiveAt: user.status === 'deactivating' && user.deactivate_at ? user.deactivate_at.toISOString() : null, ...tokens });
    });
    app.post('/v1/auth/refresh', { schema: { body: {
                type: 'object', required: ['refreshToken'], properties: { refreshToken: { type: 'string' } }
            } } }, async (req, reply) => {
        const { refreshToken } = req.body;
        const r = await pool.query('SELECT * FROM refresh_tokens WHERE token_hash=$1', [sha256hex(refreshToken)]);
        const row = r.rows[0];
        if (!row)
            return err(reply, 401, 'REFRESH_INVALID', '登录已失效，请重新登录', req.id);
        if (row.revoked_at) {
            // 已吊销令牌被重用 = 疑似窃取，整族吊销
            await pool.query('UPDATE refresh_tokens SET revoked_at=COALESCE(revoked_at, now()) WHERE family_id=$1', [row.family_id]);
            await audit(pool, { userId: row.user_id, actor: 'system', action: 'auth.refresh_reuse_detected' });
            return err(reply, 401, 'REFRESH_REUSED', '登录已失效，请重新登录', req.id);
        }
        if (new Date(row.expires_at).getTime() < Date.now())
            return err(reply, 401, 'REFRESH_EXPIRED', '登录已失效，请重新登录', req.id);
        const user = await getUserById(pool, row.user_id);
        if (!user || user.status === 'deactivated')
            return err(reply, 401, 'REFRESH_INVALID', '登录已失效，请重新登录', req.id);
        const tokens = await issueTokens(pool, cfg, row.user_id, { project: row.project ?? undefined, deviceId: row.device_id ?? undefined, familyId: row.family_id });
        await pool.query('UPDATE refresh_tokens SET revoked_at=now() WHERE id=$1', [row.id]);
        return reply.send(tokens);
    });
    const auth = (req) => req.userId;
    app.post('/v1/auth/logout', async (req, reply) => {
        const b = (req.body ?? {});
        if (b.refreshToken)
            await pool.query('UPDATE refresh_tokens SET revoked_at=now() WHERE token_hash=$1', [sha256hex(b.refreshToken)]);
        await audit(pool, { userId: auth(req), actor: 'user', action: 'auth.logout', ip: req.ip });
        return reply.send({ ok: true });
    });
    app.post('/v1/auth/change-password', { schema: { body: {
                type: 'object', required: ['oldPassword', 'newPassword'],
                properties: { oldPassword: { type: 'string' }, newPassword: { type: 'string' } }
            } } }, async (req, reply) => {
        const user = await getUserById(pool, auth(req));
        if (!user)
            return err(reply, 401, 'UNAUTHORIZED', '请先登录', req.id);
        const b = req.body;
        if (!(await reverifyPassword(ctx, user, b.oldPassword)))
            return err(reply, 403, 'PASSWORD_REVERIFY_FAILED', '当前密码不正确', req.id);
        const weak = checkPasswordStrength(b.newPassword, user.account_name_lower, cfg.weakPasswordDict);
        if (!weak.ok)
            return err(reply, 400, 'WEAK_PASSWORD', weak.reason, req.id);
        await pool.query('UPDATE users SET password_hash=$2, updated_at=now() WHERE user_id=$1', [user.user_id, await hashPassword(b.newPassword)]);
        await pool.query('UPDATE refresh_tokens SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL', [user.user_id]);
        await audit(pool, { userId: user.user_id, actor: 'user', action: 'auth.password_changed', ip: req.ip });
        return reply.send({ ok: true, note: '密码已修改，所有设备需重新登录' });
    });
    app.post('/v1/auth/deactivate', { schema: { body: {
                type: 'object', required: ['password'], properties: { password: { type: 'string' } }
            } } }, async (req, reply) => {
        const user = await getUserById(pool, auth(req));
        if (!user)
            return err(reply, 401, 'UNAUTHORIZED', '请先登录', req.id);
        if (!(await reverifyPassword(ctx, user, req.body.password)))
            return err(reply, 403, 'PASSWORD_REVERIFY_FAILED', '当前密码不正确', req.id);
        const upd = await pool.query(`UPDATE users SET status='deactivating', deactivate_at=now() + interval '7 days', updated_at=now() WHERE user_id=$1 RETURNING deactivate_at`, [user.user_id]);
        await pool.query('UPDATE refresh_tokens SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL', [user.user_id]);
        await audit(pool, { userId: user.user_id, actor: 'user', action: 'account.deactivate_requested', ip: req.ip });
        const effAt = upd.rows[0]?.deactivate_at;
        return reply.send({ ok: true, effectiveInDays: 7, deactivationEffectiveAt: effAt ? new Date(effAt).toISOString() : null, note: '注销进入 7 天冷静期，期间登录并撤销即可恢复；到期后账号与手机号清除，订单按财务要求脱钩留存，注销后无法再恢复购买' });
    });
    app.post('/v1/auth/deactivate/cancel', { ...authRate, schema: { body: {
                type: 'object', required: ['accountName', 'password', 'captchaId', 'captchaAnswer'],
                properties: { accountName: { type: 'string' }, password: { type: 'string' }, captchaId: { type: 'string' }, captchaAnswer: { type: 'string' } }
            } } }, async (req, reply) => {
        const b = req.body;
        if (!(await consumeCaptcha(ctx, b.captchaId, b.captchaAnswer)))
            return err(reply, 400, 'CAPTCHA_INVALID', '图形验证码不正确或已过期', req.id);
        const user = await getUserByName(pool, (b.accountName ?? '').toLowerCase());
        if (!user || user.status !== 'deactivating')
            return err(reply, 404, 'NOT_DEACTIVATING', '该账号不在注销冷静期', req.id);
        if (await finalizeDeactivationIfDue(pool, user))
            return err(reply, 403, 'ACCOUNT_DEACTIVATED', '冷静期已结束，账号已注销', req.id);
        if (!(await verifyPassword(user.password_hash, b.password)))
            return err(reply, 401, 'INVALID_CREDENTIALS', '账号或密码不正确', req.id);
        await pool.query(`UPDATE users SET status='active', deactivate_at=NULL, updated_at=now() WHERE user_id=$1`, [user.user_id]);
        await audit(pool, { userId: user.user_id, actor: 'user', action: 'account.deactivate_cancelled', ip: req.ip });
        return reply.send({ ok: true });
    });
    app.get('/v1/me', async (req, reply) => {
        const user = await getUserById(pool, auth(req));
        if (!user)
            return err(reply, 401, 'UNAUTHORIZED', '请先登录', req.id);
        const ph = await pool.query('SELECT phone_cipher FROM user_phones WHERE user_id=$1', [user.user_id]);
        let phoneMasked = null;
        if (ph.rows[0]) {
            const { decryptPhone } = await import('../lib/crypto.js');
            phoneMasked = maskPhone(decryptPhone(cfg.phoneEncKey, ph.rows[0].phone_cipher));
        }
        return reply.send({ userId: user.user_id, accountName: user.account_name, status: user.status, deactivationEffectiveAt: user.status === 'deactivating' && user.deactivate_at ? user.deactivate_at.toISOString() : null, phoneBound: Boolean(ph.rows[0]), phoneMasked });
    });
    app.post('/v1/me/phone/bind', { schema: { body: {
                type: 'object', required: ['phone', 'password'],
                properties: { phone: { type: 'string' }, password: { type: 'string' } }
            } } }, async (req, reply) => {
        const user = await getUserById(pool, auth(req));
        if (!user)
            return err(reply, 401, 'UNAUTHORIZED', '请先登录', req.id);
        const b = req.body;
        if (!(await reverifyPassword(ctx, user, b.password)))
            return err(reply, 403, 'PASSWORD_REVERIFY_FAILED', '当前密码不正确', req.id);
        if (!/^1[3-9]\d{9}$/.test(b.phone))
            return err(reply, 400, 'PHONE_INVALID', '手机号格式不正确', req.id);
        const h = phoneHash(cfg.phoneHmacKey, b.phone);
        const dup = await pool.query('SELECT user_id FROM user_phones WHERE phone_hash=$1', [h]);
        if (dup.rows[0] && dup.rows[0].user_id !== user.user_id)
            return err(reply, 409, 'PHONE_TAKEN', '该手机号已绑定其他账号', req.id);
        await pool.query(`INSERT INTO user_phones(user_id, phone_cipher, phone_hash) VALUES ($1,$2,$3)
       ON CONFLICT (user_id) DO UPDATE SET phone_cipher=EXCLUDED.phone_cipher, phone_hash=EXCLUDED.phone_hash, bound_at=now()`, [user.user_id, encryptPhone(cfg.phoneEncKey, b.phone), h]);
        await audit(pool, { userId: user.user_id, actor: 'user', action: 'phone.bound', detail: { phone: maskPhone(b.phone) }, ip: req.ip });
        return reply.send({ ok: true, note: '手机号已绑定（本轮为录入绑定，短信验证码确认随短信通道启用后补）' });
    });
    app.post('/v1/me/phone/unbind', { schema: { body: {
                type: 'object', required: ['password'], properties: { password: { type: 'string' } }
            } } }, async (req, reply) => {
        const user = await getUserById(pool, auth(req));
        if (!user)
            return err(reply, 401, 'UNAUTHORIZED', '请先登录', req.id);
        if (!(await reverifyPassword(ctx, user, req.body.password)))
            return err(reply, 403, 'PASSWORD_REVERIFY_FAILED', '当前密码不正确', req.id);
        await pool.query('DELETE FROM user_phones WHERE user_id=$1', [user.user_id]);
        await audit(pool, { userId: user.user_id, actor: 'user', action: 'phone.unbound', ip: req.ip });
        return reply.send({ ok: true });
    });
}
