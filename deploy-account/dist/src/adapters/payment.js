import { createHmac } from 'node:crypto';
import { safeEqual } from '../lib/crypto.js';
/** v1 唯一启用的渠道：模拟支付。用 HMAC-SHA256 签名模拟真实渠道的验签环节。 */
export class MockPaymentProvider {
    secret;
    channel = 'mock';
    configured = true;
    constructor(secret) {
        this.secret = secret;
    }
    sign(cb) {
        return createHmac('sha256', this.secret)
            .update(`${cb.orderNo}.${cb.platformNo}.${cb.amountCents}.${cb.paid ? 'paid' : 'failed'}`).digest('hex');
    }
    verifyCallback(headers, body) {
        const b = body;
        if (!b || typeof b.orderNo !== 'string' || typeof b.platformNo !== 'string' || typeof b.amountCents !== 'number')
            return null;
        const cb = { orderNo: b.orderNo, platformNo: b.platformNo, amountCents: b.amountCents, paid: b.status === 'paid' };
        const sig = headers['x-mock-signature'];
        if (typeof sig !== 'string' || !safeEqual(sig, this.sign(cb)))
            return null;
        return cb;
    }
}
/** 真实渠道骨架：商户参数未到位，configured=false，建单时明确拒绝并回报未配置。 */
export class UnconfiguredProvider {
    channel;
    configured = false;
    constructor(channel) {
        this.channel = channel;
    }
    verifyCallback() { return null; }
}
