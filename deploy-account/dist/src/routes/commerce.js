import { randomBytes } from 'node:crypto';
import { err } from './auth.js';
import { MockPaymentProvider, UnconfiguredProvider } from '../adapters/payment.js';
import { AlipayPaymentProvider } from '../adapters/alipay.js';
import { signEntitlementCredential } from '../lib/tokens.js';
import { audit } from '../lib/audit.js';
const auth = (req) => req.userId;
export async function rebuildEntitlement(pool, userId, project) {
    const r = await pool.query(`SELECT order_no, paid_at FROM orders WHERE user_id=$1 AND project=$2 AND status='paid' ORDER BY paid_at ASC LIMIT 1`, [userId, project]);
    const paid = r.rows[0];
    if (!paid) {
        await pool.query(`INSERT INTO entitlements(user_id, project, is_pro) VALUES ($1,$2,false)
       ON CONFLICT (user_id, project) DO UPDATE SET is_pro=false, source_order_no=NULL, effective_at=NULL, updated_at=now()`, [userId, project]);
        return { isPro: false, sourceOrderNo: null, effectiveAt: null };
    }
    await pool.query(`INSERT INTO entitlements(user_id, project, is_pro, source_order_no, effective_at) VALUES ($1,$2,true,$3,$4)
     ON CONFLICT (user_id, project) DO UPDATE SET is_pro=true, source_order_no=EXCLUDED.source_order_no, effective_at=EXCLUDED.effective_at, updated_at=now()`, [userId, project, paid.order_no, paid.paid_at]);
    return { isPro: true, sourceOrderNo: paid.order_no, effectiveAt: paid.paid_at };
}
/** 全量按订单重建某项目全部权益（恢复演练/对账用）。 */
export async function rebuildAllEntitlements(pool, project) {
    const users = await pool.query(`SELECT DISTINCT user_id FROM orders WHERE project=$1 AND user_id IS NOT NULL`, [project]);
    for (const row of users.rows)
        await rebuildEntitlement(pool, row.user_id, project);
    return users.rows.length;
}
async function entitlementView(ctx, userId, project) {
    const r = await ctx.pool.query('SELECT * FROM entitlements WHERE user_id=$1 AND project=$2', [userId, project]);
    const e = r.rows[0] ?? { is_pro: false, source_order_no: null, effective_at: null };
    const credential = await signEntitlementCredential(ctx.cfg, {
        userId, project, isPro: Boolean(e.is_pro), sourceOrderNo: e.source_order_no ?? null,
    });
    return {
        project, isPro: Boolean(e.is_pro), sourceOrderNo: e.source_order_no ?? null,
        effectiveAt: e.effective_at ?? null, credential, credentialExpiresIn: ctx.cfg.credentialTtlSec,
    };
}
/** 订单置 paid 的事务段（状态更新 + 事件留痕同事务），mock 与支付宝回调共用。 */
async function markOrderPaid(pool, orderNo, fromStatus, platformNo) {
    const client = await pool.connect();
    try {
        await client.query('BEGIN');
        await client.query('UPDATE orders SET status=\'paid\', pay_platform_no=$2, paid_at=now() WHERE order_no=$1', [orderNo, platformNo]);
        await client.query('INSERT INTO order_events(order_no, from_status, to_status, actor) VALUES ($1,$2,\'paid\',\'payment_callback\')', [orderNo, fromStatus]);
        await client.query('COMMIT');
    }
    catch (e) {
        await client.query('ROLLBACK');
        throw e;
    }
    finally {
        client.release();
    }
}
export async function registerCommerceRoutes(app, ctx) {
    const { pool, cfg } = ctx;
    const providers = new Map([
        ['mock', new MockPaymentProvider(cfg.mockPaySecret)],
        ['wechat', new UnconfiguredProvider('wechat')],
        ['alipay', cfg.alipay ? new AlipayPaymentProvider(cfg.alipay) : new UnconfiguredProvider('alipay')],
    ]);
    app.post('/v1/orders', { schema: { body: {
                type: 'object', required: ['project', 'sku', 'channel'],
                properties: { project: { type: 'string' }, sku: { type: 'string' }, channel: { type: 'string' } }
            } } }, async (req, reply) => {
        const userId = auth(req);
        const b = req.body;
        const provider = providers.get(b.channel);
        if (!provider)
            return err(reply, 400, 'CHANNEL_INVALID', '支付渠道不正确', req.id);
        if (!provider.configured)
            return err(reply, 501, 'CHANNEL_NOT_CONFIGURED', '该支付渠道尚未开通', req.id);
        const p = await pool.query(`SELECT pr.*, pj.display_name AS project_display_name FROM products pr
       JOIN projects pj ON pj.project = pr.project
       WHERE pr.project=$1 AND pr.sku=$2 AND pr.status='active'`, [b.project, b.sku]);
        if (!p.rows[0])
            return err(reply, 404, 'PRODUCT_NOT_FOUND', '商品不存在', req.id);
        const orderNo = `JR${Date.now()}${randomBytes(4).toString('hex').toUpperCase()}`;
        // 金额只认服务端 products 配置，忽略客户端任何金额字段
        await pool.query('INSERT INTO orders(order_no, user_id, project, sku, channel, amount_cents, currency) VALUES ($1,$2,$3,$4,$5,$6,$7)', [orderNo, userId, b.project, b.sku, b.channel, p.rows[0].amount_cents, p.rows[0].currency]);
        await pool.query('INSERT INTO order_events(order_no, from_status, to_status, actor) VALUES ($1,NULL,\'created\',\'user\')', [orderNo]);
        await audit(pool, { userId, actor: 'user', action: 'order.created', project: b.project, detail: { orderNo, channel: b.channel } });
        // 有建单参数能力的渠道（如支付宝 orderString）在此生成 payParams；subject 用项目展示名口径，服务端生成
        const payParams = provider.createPayParams
            ? provider.createPayParams({ orderNo, amountCents: p.rows[0].amount_cents, subject: `${p.rows[0].project_display_name} Pro` })
            : undefined;
        return reply.code(201).send({ orderNo, amountCents: p.rows[0].amount_cents, currency: p.rows[0].currency, channel: b.channel, status: 'created', ...(payParams ? { payParams } : {}) });
    });
    app.get('/v1/orders/:orderNo', async (req, reply) => {
        const { orderNo } = req.params;
        const r = await pool.query('SELECT * FROM orders WHERE order_no=$1 AND user_id=$2', [orderNo, auth(req)]);
        if (!r.rows[0])
            return err(reply, 404, 'ORDER_NOT_FOUND', '订单不存在', req.id);
        const o = r.rows[0];
        return reply.send({ orderNo: o.order_no, project: o.project, sku: o.sku, channel: o.channel, amountCents: o.amount_cents, currency: o.currency, status: o.status, createdAt: o.created_at, paidAt: o.paid_at });
    });
    // 支付宝异步通知（公开路径，靠 RSA2 验签把关）：应答必须是纯文本 success/failure（支付宝只认响应体），
    // 故不走下方通用 JSON 回调。流程同口径：验签 → 订单/金额核对 → 幂等置 paid → 发权益；失败一律回 failure 并留痕。
    app.post('/v1/payments/alipay/callback', async (req, reply) => {
        const provider = providers.get('alipay');
        if (!provider || !provider.configured)
            return err(reply, 501, 'CHANNEL_NOT_CONFIGURED', '该支付渠道尚未开通', req.id);
        const text = (s) => reply.type('text/plain; charset=utf-8').send(s);
        const form = (req.body ?? {});
        const outTradeNo = typeof form.out_trade_no === 'string' ? form.out_trade_no : null;
        const cb = provider.verifyCallback(req.headers, req.body);
        if (!cb) {
            await audit(pool, { actor: 'payment_callback', action: 'payment.callback_rejected', detail: { channel: 'alipay', reason: 'verify_failed', outTradeNo } });
            return text('failure');
        }
        const r = await pool.query('SELECT * FROM orders WHERE order_no=$1', [cb.orderNo]);
        const order = r.rows[0];
        if (!order || order.channel !== 'alipay') {
            await audit(pool, { actor: 'payment_callback', action: 'payment.callback_rejected', detail: { channel: 'alipay', reason: 'order_not_found', outTradeNo: cb.orderNo } });
            return text('failure');
        }
        if (order.amount_cents !== cb.amountCents) {
            await pool.query('INSERT INTO order_events(order_no, from_status, to_status, actor, reason) VALUES ($1,$2,$2,\'payment_callback\',\'amount_mismatch\')', [cb.orderNo, order.status]);
            return text('failure');
        }
        if (order.status === 'paid') {
            if (order.pay_platform_no === cb.platformNo)
                return text('success'); // 重复通知：幂等确认，不重复下发
            await pool.query('INSERT INTO order_events(order_no, from_status, to_status, actor, reason) VALUES ($1,$2,$2,\'payment_callback\',\'callback_conflict\')', [cb.orderNo, order.status]);
            return text('failure');
        }
        if (!cb.paid) {
            const tradeStatus = typeof form.trade_status === 'string' ? form.trade_status : 'unknown';
            await pool.query('INSERT INTO order_events(order_no, from_status, to_status, actor, reason) VALUES ($1,$2,$2,\'payment_callback\',$3)', [cb.orderNo, order.status, `trade_status:${tradeStatus}`]);
            return text('success'); // 非成功状态已留痕确认，通知无需重试
        }
        await markOrderPaid(pool, cb.orderNo, order.status, cb.platformNo);
        await rebuildEntitlement(pool, order.user_id, order.project);
        await audit(pool, { userId: order.user_id, actor: 'system', action: 'entitlement.granted', project: order.project, detail: { orderNo: cb.orderNo } });
        return text('success');
    });
    // 支付回调（公开路径，靠渠道验签把关）：验签 → 金额核对 → 幂等置 paid → 发权益
    app.post('/v1/payments/:channel/callback', async (req, reply) => {
        const { channel } = req.params;
        const provider = providers.get(channel);
        if (!provider || !provider.configured)
            return err(reply, 501, 'CHANNEL_NOT_CONFIGURED', '该支付渠道尚未开通', req.id);
        const cb = provider.verifyCallback(req.headers, req.body);
        if (!cb)
            return err(reply, 400, 'CALLBACK_SIGNATURE_INVALID', '回调验签失败', req.id);
        const r = await pool.query('SELECT * FROM orders WHERE order_no=$1', [cb.orderNo]);
        const order = r.rows[0];
        if (!order)
            return err(reply, 404, 'ORDER_NOT_FOUND', '订单不存在', req.id);
        if (order.amount_cents !== cb.amountCents)
            return err(reply, 400, 'CALLBACK_AMOUNT_MISMATCH', '回调金额与订单不一致', req.id);
        if (order.status === 'paid') {
            if (order.pay_platform_no === cb.platformNo)
                return reply.send({ ok: true, duplicated: true });
            return err(reply, 409, 'CALLBACK_CONFLICT', '订单已由其他支付单号完成', req.id);
        }
        if (!cb.paid) {
            await pool.query('INSERT INTO order_events(order_no, from_status, to_status, actor, reason) VALUES ($1,$2,$2,\'payment_callback\',\'payment_failed\')', [cb.orderNo, order.status]);
            return reply.send({ ok: true, paid: false });
        }
        await markOrderPaid(pool, cb.orderNo, order.status, cb.platformNo);
        await rebuildEntitlement(pool, order.user_id, order.project);
        await audit(pool, { userId: order.user_id, actor: 'system', action: 'entitlement.granted', project: order.project, detail: { orderNo: cb.orderNo } });
        return reply.send({ ok: true, paid: true });
    });
    app.get('/v1/entitlements', async (req, reply) => {
        const { project } = req.query;
        if (!project)
            return err(reply, 400, 'PROJECT_REQUIRED', '缺少 project 参数', req.id);
        return reply.send(await entitlementView(ctx, auth(req), project));
    });
    app.post('/v1/entitlements/restore', { schema: { body: {
                type: 'object', required: ['project'], properties: { project: { type: 'string' } }
            } } }, async (req, reply) => {
        const { project } = req.body;
        const userId = auth(req);
        await rebuildEntitlement(pool, userId, project);
        await audit(pool, { userId, actor: 'user', action: 'entitlement.restored', project });
        return reply.send(await entitlementView(ctx, userId, project));
    });
}
