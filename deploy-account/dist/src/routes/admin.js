import { randomBytes } from 'node:crypto';
import { err } from './auth.js';
import { safeEqual } from '../lib/crypto.js';
import { hashPassword } from '../lib/password.js';
import { rebuildEntitlement } from './commerce.js';
import { audit } from '../lib/audit.js';
/** 客服后台：独立管理员令牌鉴权。凭订单号核验后重置密码 / 补恢复权益，全程审计。 */
export async function registerAdminRoutes(app, ctx) {
    const { pool, cfg } = ctx;
    app.addHook('onRequest', async (req, reply) => {
        if (!req.url.startsWith('/v1/admin'))
            return;
        const token = req.headers['x-admin-token'];
        if (typeof token !== 'string' || !safeEqual(token, cfg.adminToken))
            return err(reply, 401, 'ADMIN_UNAUTHORIZED', '管理员鉴权失败', req.id);
    });
    app.get('/v1/admin/orders/:orderNo', async (req, reply) => {
        const { orderNo } = req.params;
        const r = await pool.query('SELECT * FROM orders WHERE order_no=$1', [orderNo]);
        if (!r.rows[0])
            return err(reply, 404, 'ORDER_NOT_FOUND', '订单不存在', req.id);
        const o = r.rows[0];
        const ev = await pool.query('SELECT from_status, to_status, actor, reason, created_at FROM order_events WHERE order_no=$1 ORDER BY id', [orderNo]);
        return reply.send({
            orderNo: o.order_no, userId: o.user_id, project: o.project, sku: o.sku, channel: o.channel,
            amountCents: o.amount_cents, status: o.status, payPlatformNo: o.pay_platform_no,
            decoupled: Boolean(o.decoupled_at), createdAt: o.created_at, paidAt: o.paid_at, events: ev.rows,
        });
    });
    app.post('/v1/admin/by-order/reset-password', { schema: { body: {
                type: 'object', required: ['orderNo', 'payPlatformNo'],
                properties: { orderNo: { type: 'string' }, payPlatformNo: { type: 'string' } }
            } } }, async (req, reply) => {
        const b = req.body;
        const r = await pool.query('SELECT * FROM orders WHERE order_no=$1', [b.orderNo]);
        const o = r.rows[0];
        if (!o || o.status !== 'paid' || o.pay_platform_no !== b.payPlatformNo || !o.user_id) {
            await audit(pool, { actor: 'admin', action: 'admin.reset_rejected', detail: { orderNo: b.orderNo } });
            return err(reply, 404, 'ORDER_VERIFY_FAILED', '订单核验未通过（订单不存在、未支付或支付单号不符）', req.id);
        }
        const tempPassword = `Jr${randomBytes(9).toString('base64').replace(/[^A-Za-z0-9]/g, '')}9x`;
        await pool.query('UPDATE users SET password_hash=$2, failed_count=0, lock_count=0, locked_until=NULL, updated_at=now() WHERE user_id=$1', [o.user_id, await hashPassword(tempPassword)]);
        await pool.query('UPDATE refresh_tokens SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL', [o.user_id]);
        await rebuildEntitlement(pool, o.user_id, o.project);
        await audit(pool, { userId: o.user_id, actor: 'admin', action: 'admin.password_reset_by_order', project: o.project, detail: { orderNo: b.orderNo } });
        // 临时密码只在此响应出现一次，交付口径：客服线下核身后告知用户，登录后立即改密；不写日志
        return reply.send({ ok: true, userId: o.user_id, tempPassword, note: '临时密码仅显示这一次，请线下核身后交付用户并提醒立即改密' });
    });
    app.post('/v1/admin/by-order/grant', { schema: { body: {
                type: 'object', required: ['orderNo', 'payPlatformNo'],
                properties: { orderNo: { type: 'string' }, payPlatformNo: { type: 'string' } }
            } } }, async (req, reply) => {
        const b = req.body;
        const r = await pool.query('SELECT * FROM orders WHERE order_no=$1', [b.orderNo]);
        const o = r.rows[0];
        if (!o || o.status !== 'paid' || o.pay_platform_no !== b.payPlatformNo || !o.user_id) {
            await audit(pool, { actor: 'admin', action: 'admin.grant_rejected', detail: { orderNo: b.orderNo } });
            return err(reply, 404, 'ORDER_VERIFY_FAILED', '订单核验未通过（订单不存在、未支付或支付单号不符）', req.id);
        }
        const ent = await rebuildEntitlement(pool, o.user_id, o.project);
        await audit(pool, { userId: o.user_id, actor: 'admin', action: 'admin.entitlement_rebuilt', project: o.project, detail: { orderNo: b.orderNo } });
        return reply.send({ ok: true, ...ent });
    });
    app.get('/v1/admin/audit', async (req, reply) => {
        const { userId, limit } = req.query;
        const n = Math.min(Number(limit ?? 100), 500);
        const r = userId
            ? await pool.query('SELECT id, user_id, actor, action, project, detail, created_at FROM audit_logs WHERE user_id=$1 ORDER BY id DESC LIMIT $2', [userId, n])
            : await pool.query('SELECT id, user_id, actor, action, project, detail, created_at FROM audit_logs ORDER BY id DESC LIMIT $1', [n]);
        return reply.send({ items: r.rows });
    });
}
