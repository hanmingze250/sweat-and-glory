import { createSign, createVerify } from 'node:crypto';
/** 分 → 元字符串（两位小数，整数运算避免浮点误差）：2800 → "28.00"。 */
export function centsToYuan(cents) {
    return `${Math.floor(cents / 100)}.${String(cents % 100).padStart(2, '0')}`;
}
/** 元字符串 → 分：只接受 "28" / "28.0" / "28.00" 形式，非法返回 null。 */
export function yuanToCents(s) {
    const m = /^(\d+)(?:\.(\d{1,2}))?$/.exec(s.trim());
    if (!m)
        return null;
    return Number(m[1]) * 100 + Number((m[2] ?? '').padEnd(2, '0'));
}
/** 待签字符串：键升序、剔除空值与 exclude 中的键，k=v 以 & 拼接（值为未编码原文）。 */
function signContent(params, exclude) {
    return Object.keys(params)
        .filter((k) => !exclude.includes(k) && params[k] !== '')
        .sort()
        .map((k) => `${k}=${params[k]}`)
        .join('&');
}
function rsaSign(content, key) {
    const s = createSign('RSA-SHA256');
    s.update(content, 'utf8');
    return s.sign(key, 'base64');
}
function rsaVerify(content, signBase64, key) {
    try {
        const v = createVerify('RSA-SHA256');
        v.update(content, 'utf8');
        return v.verify(key, signBase64, 'base64');
    }
    catch {
        return false;
    }
}
/** 支付宝时间格式 yyyy-MM-dd HH:mm:ss（Asia/Shanghai）。 */
function alipayTimestamp(d = new Date()) {
    const parts = new Intl.DateTimeFormat('en-CA', {
        timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit',
        hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
    }).formatToParts(d);
    const g = (t) => parts.find((p) => p.type === t).value;
    return `${g('year')}-${g('month')}-${g('day')} ${g('hour')}:${g('minute')}:${g('second')}`;
}
/** 从网关响应原文中截出 alipay_*_response 节点的原始 JSON 子串（验签须用原文，不得重序列化）。 */
function extractResponseNode(raw, node) {
    const marker = `"${node}":`;
    const at = raw.indexOf(marker);
    if (at < 0)
        return null;
    const start = raw.indexOf('{', at + marker.length);
    if (start < 0)
        return null;
    let depth = 0;
    let inStr = false;
    let esc = false;
    for (let i = start; i < raw.length; i++) {
        const c = raw[i];
        if (inStr) {
            if (esc)
                esc = false;
            else if (c === '\\')
                esc = true;
            else if (c === '"')
                inStr = false;
        }
        else if (c === '"')
            inStr = true;
        else if (c === '{')
            depth++;
        else if (c === '}') {
            depth--;
            if (depth === 0)
                return raw.slice(start, i + 1);
        }
    }
    return null;
}
/**
 * 支付宝真实渠道（APP 支付，RSA2）。
 * 下单：alipay.trade.app.pay 生成签名 orderString 交客户端拉起支付宝 App；
 * 回调：异步通知表单 RSA2 验签 + app_id/seller_id/金额校验，口径与 mock 一致（状态机在路由层复用）；
 * 查询：alipay.trade.query 封装供 restore/对账主动查单（响应验签后才采信）。
 */
export class AlipayPaymentProvider {
    opts;
    channel = 'alipay';
    configured = true;
    gateway;
    fetchFn;
    constructor(opts) {
        this.opts = opts;
        this.gateway = opts.gateway ?? 'https://openapi.alipay.com/gateway.do';
        this.fetchFn = opts.fetchFn ?? fetch;
    }
    createPayParams(input) {
        const bizContent = JSON.stringify({
            out_trade_no: input.orderNo,
            total_amount: centsToYuan(input.amountCents),
            subject: input.subject,
            product_code: 'QUICK_MSECURITY_PAY',
        });
        const params = {
            app_id: this.opts.appId,
            method: 'alipay.trade.app.pay',
            charset: 'utf-8',
            sign_type: 'RSA2',
            timestamp: alipayTimestamp(),
            version: '1.0',
            notify_url: this.opts.notifyUrl,
            biz_content: bizContent,
        };
        // 请求签名：待签字符串剔除 sign（sign_type 参与签名）
        const sign = rsaSign(signContent(params, ['sign']), this.opts.privateKey);
        const orderString = Object.keys(params).sort()
            .map((k) => `${k}=${encodeURIComponent(params[k])}`)
            .join('&') + `&sign=${encodeURIComponent(sign)}`;
        return { orderString };
    }
    verifyCallback(_headers, body) {
        if (!body || typeof body !== 'object')
            return null;
        const raw = body;
        const params = {};
        for (const [k, v] of Object.entries(raw))
            if (typeof v === 'string')
                params[k] = v;
        const sign = params.sign;
        if (!sign)
            return null;
        if (params.sign_type !== undefined && params.sign_type !== 'RSA2')
            return null;
        // 卖家与应用校验：不是本商户/本应用的通知一律拒绝
        if (params.app_id !== this.opts.appId)
            return null;
        if (params.seller_id !== this.opts.sellerId)
            return null;
        const orderNo = params.out_trade_no;
        const platformNo = params.trade_no;
        const amountCents = params.total_amount !== undefined ? yuanToCents(params.total_amount) : null;
        if (!orderNo || !platformNo || amountCents === null)
            return null;
        // 通知验签：待签字符串剔除 sign 与 sign_type
        if (!rsaVerify(signContent(params, ['sign', 'sign_type']), sign, this.opts.alipayPublicKey))
            return null;
        const status = params.trade_status;
        return {
            orderNo,
            platformNo,
            amountCents,
            paid: status === 'TRADE_SUCCESS' || status === 'TRADE_FINISHED',
        };
    }
    /** 主动查单（alipay.trade.query）：供权益 restore/对账时向支付宝核对订单状态，响应验签通过才返回。 */
    async queryTrade(orderNo) {
        const params = {
            app_id: this.opts.appId,
            method: 'alipay.trade.query',
            charset: 'utf-8',
            sign_type: 'RSA2',
            timestamp: alipayTimestamp(),
            version: '1.0',
            biz_content: JSON.stringify({ out_trade_no: orderNo }),
        };
        const sign = rsaSign(signContent(params, ['sign']), this.opts.privateKey);
        const form = new URLSearchParams({ ...params, sign });
        const res = await this.fetchFn(this.gateway, {
            method: 'POST',
            headers: { 'content-type': 'application/x-www-form-urlencoded;charset=utf-8' },
            body: form.toString(),
        });
        if (!res.ok)
            throw new Error(`alipay gateway http ${res.status}`);
        const raw = await res.text();
        const nodeRaw = extractResponseNode(raw, 'alipay_trade_query_response');
        if (!nodeRaw)
            throw new Error('alipay gateway response node missing');
        let parsed;
        try {
            parsed = JSON.parse(raw);
        }
        catch {
            throw new Error('alipay gateway response not json');
        }
        const respSign = parsed.sign;
        if (typeof respSign !== 'string' || !rsaVerify(nodeRaw, respSign, this.opts.alipayPublicKey)) {
            throw new Error('alipay gateway response signature invalid');
        }
        const node = parsed.alipay_trade_query_response;
        if (node.code !== '10000') {
            throw new Error(`alipay trade query failed: ${String(node.code)} ${String(node.sub_msg ?? node.msg ?? '')}`.trim());
        }
        return {
            tradeStatus: String(node.trade_status ?? ''),
            tradeNo: typeof node.trade_no === 'string' ? node.trade_no : null,
            totalAmountCents: typeof node.total_amount === 'string' ? yuanToCents(node.total_amount) : null,
        };
    }
}
