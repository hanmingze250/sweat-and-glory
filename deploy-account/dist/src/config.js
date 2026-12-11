import { readFileSync } from 'node:fs';
import { createPrivateKey, createPublicKey } from 'node:crypto';
import { findAssetDir } from './db.js';
/** 简易 .env 装载（不引第三方依赖）：已存在的环境变量优先。 */
export function loadDotEnv(path = '.env') {
    try {
        for (const line of readFileSync(path, 'utf8').split(/\r?\n/)) {
            const m = line.match(/^([A-Z0-9_]+)=(.*)$/);
            if (m && !process.env[m[1]])
                process.env[m[1]] = m[2];
        }
    }
    catch { /* 无 .env 时忽略，全部走真实环境变量 */ }
}
function req(name) {
    const v = process.env[name];
    if (!v)
        throw new Error(`missing env ${name}`);
    return v;
}
export function loadWeakDict() {
    try {
        const path = new URL('weak-passwords.txt', findAssetDir('config'));
        return new Set(readFileSync(path, 'utf8').split(/\r?\n/).map((s) => s.trim().toLowerCase()).filter(Boolean));
    }
    catch {
        return new Set();
    }
}
export function configFromKeyMaterial(databaseUrl, k, overrides = {}) {
    return {
        databaseUrl,
        port: 8388,
        host: '127.0.0.1',
        authPrivateKey: createPrivateKey(k.authPrivatePem),
        authPublicKey: createPublicKey(k.authPublicPem),
        entitlementPrivateKey: createPrivateKey(k.entitlementPrivatePem),
        entitlementPublicKey: createPublicKey(k.entitlementPublicPem),
        phoneEncKey: Buffer.from(k.phoneEncKeyHex, 'hex'),
        phoneHmacKey: Buffer.from(k.phoneHmacKeyHex, 'hex'),
        mockPaySecret: k.mockPaySecret,
        adminToken: k.adminToken,
        alipay: null,
        accessTokenTtlSec: 15 * 60,
        refreshTokenTtlSec: 30 * 24 * 3600,
        credentialTtlSec: 180 * 24 * 3600,
        captchaTtlSec: 5 * 60,
        maxDevicesPerProject: 5,
        loginMaxFailures: 5,
        weakPasswordDict: loadWeakDict(),
        ...overrides,
    };
}
/**
 * 支付宝配置装载：ALIPAY_APP_ID / ALIPAY_PRIVATE_KEY_PATH / ALIPAY_PUBLIC_KEY_PATH / ALIPAY_NOTIFY_URL
 * 四项齐全且密钥文件可读才算已配置；缺任一或读失败返回 null（渠道保持未配置、回 501，不阻断服务启动）。
 * ALIPAY_GATEWAY 缺省官方网关；ALIPAY_SELLER_ID 缺省本公司商户号。
 */
export function loadAlipayFromEnv() {
    const appId = process.env.ALIPAY_APP_ID;
    const privPath = process.env.ALIPAY_PRIVATE_KEY_PATH;
    const pubPath = process.env.ALIPAY_PUBLIC_KEY_PATH;
    const notifyUrl = process.env.ALIPAY_NOTIFY_URL;
    if (!appId || !privPath || !pubPath || !notifyUrl)
        return null;
    try {
        return {
            appId,
            sellerId: process.env.ALIPAY_SELLER_ID ?? '2088980978105436',
            privateKey: createPrivateKey(readFileSync(privPath, 'utf8')),
            alipayPublicKey: createPublicKey(readFileSync(pubPath, 'utf8')),
            notifyUrl,
            gateway: process.env.ALIPAY_GATEWAY ?? 'https://openapi.alipay.com/gateway.do',
        };
    }
    catch {
        return null;
    }
}
export function loadConfigFromEnv() {
    const read = (p) => readFileSync(p, 'utf8');
    return configFromKeyMaterial(req('DATABASE_URL'), {
        authPrivatePem: read(req('AUTH_PRIVATE_KEY_PATH')),
        authPublicPem: read(req('AUTH_PUBLIC_KEY_PATH')),
        entitlementPrivatePem: read(req('ENTITLEMENT_PRIVATE_KEY_PATH')),
        entitlementPublicPem: read(req('ENTITLEMENT_PUBLIC_KEY_PATH')),
        phoneEncKeyHex: req('PHONE_ENC_KEY_HEX'),
        phoneHmacKeyHex: req('PHONE_HMAC_KEY_HEX'),
        mockPaySecret: req('MOCK_PAY_SECRET'),
        adminToken: req('ADMIN_TOKEN'),
    }, {
        port: Number(process.env.PORT ?? 8388),
        host: process.env.HOST ?? '127.0.0.1',
        alipay: loadAlipayFromEnv(),
    });
}
