import Fastify from 'fastify';
import rateLimit from '@fastify/rate-limit';
import { verifyAccessToken } from './lib/tokens.js';
import { registerAuthRoutes } from './routes/auth.js';
import { registerCommerceRoutes } from './routes/commerce.js';
import { registerAdminRoutes } from './routes/admin.js';
const PUBLIC_PATHS = [/^\/v1\/health$/, /^\/v1\/captcha$/, /^\/v1\/auth\/(register|login|deactivate\/cancel)$/, /^\/v1\/auth\/refresh$/, /^\/v1\/payments\/[^/]+\/callback$/, /^\/v1\/admin\//];
export async function buildApp(pool, cfg) {
    const app = Fastify({ trustProxy: ['127.0.0.1'], logger: { redact: ['req.headers.authorization', 'req.body.password', 'req.body.oldPassword', 'req.body.newPassword'] } });
    await app.register(rateLimit, { max: 300, timeWindow: '1 minute' });
    // 支付宝异步通知是 application/x-www-form-urlencoded：统一解析为字段对象（其余回调仍走 JSON）。
    // 验签须用解码后的字段原值，故在此按 URLSearchParams 语义解码，不保留原始串。
    app.addContentTypeParser('application/x-www-form-urlencoded', { parseAs: 'string' }, (_req, body, done) => {
        try {
            const out = {};
            for (const [k, v] of new URLSearchParams(body))
                out[k] = v;
            done(null, out);
        }
        catch (e) {
            done(e);
        }
    });
    app.setErrorHandler((e, req, reply) => {
        if (e.validation) {
            return reply.code(400).send({ code: 'VALIDATION_FAILED', message: '请求参数不正确', requestId: req.id });
        }
        req.log.error(e);
        return reply.code(500).send({ code: 'INTERNAL', message: '江软新兴账号服务暂时不可用，请稍后再试', requestId: req.id });
    });
    app.addHook('onRequest', async (req, reply) => {
        const path = req.url.split('?')[0];
        if (PUBLIC_PATHS.some((re) => re.test(path)))
            return;
        const header = req.headers.authorization;
        if (!header?.startsWith('Bearer ')) {
            return reply.code(401).send({ code: 'UNAUTHORIZED', message: '请先登录', requestId: req.id });
        }
        try {
            const userId = await verifyAccessToken(cfg, header.slice(7));
            req.userId = userId;
        }
        catch {
            return reply.code(401).send({ code: 'TOKEN_INVALID', message: '登录已失效，请重新登录', requestId: req.id });
        }
    });
    app.get('/v1/health', async () => {
        await pool.query('SELECT 1');
        return { service: '江软新兴账号', internal: 'jiangruan-account', version: '1.0.0', status: 'ok' };
    });
    const ctx = { pool, cfg };
    await registerAuthRoutes(app, ctx);
    await registerCommerceRoutes(app, ctx);
    await registerAdminRoutes(app, ctx);
    return app;
}
