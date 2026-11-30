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
    });
}
