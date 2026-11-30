import { generateKeyPairSync, randomBytes } from 'node:crypto';
import { mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { existsSync as _exists } from 'node:fs';
/** 从脚本所在目录向上找到含 package.json 的工程根（兼容 scripts/ 与 dist/scripts/ 两种布局）。 */
function projectRoot() {
    let d = dirname(fileURLToPath(import.meta.url));
    while (!_exists(join(d, 'package.json'))) {
        const p = dirname(d);
        if (p === d)
            throw new Error('project root not found');
        d = p;
    }
    return d;
}
/** 生成两对 Ed25519 密钥（登录令牌/权益凭证分离）+ 手机号密钥 + 模拟支付/管理员密钥，写入 secrets/。已存在则拒绝覆盖。 */
const dir = join(projectRoot(), 'secrets');
mkdirSync(dir, { recursive: true });
function write(name, content) {
    const p = join(dir, name);
    if (existsSync(p))
        throw new Error(`refuse to overwrite existing ${name}`);
    writeFileSync(p, content, { mode: 0o600 });
}
for (const prefix of ['auth', 'entitlement']) {
    const { privateKey, publicKey } = generateKeyPairSync('ed25519');
    write(`${prefix}_private.pem`, privateKey.export({ type: 'pkcs8', format: 'pem' }).toString());
    write(`${prefix}_public.pem`, publicKey.export({ type: 'spki', format: 'pem' }).toString());
}
write('generated-secrets.txt', [
    `PHONE_ENC_KEY_HEX=${randomBytes(32).toString('hex')}`,
    `PHONE_HMAC_KEY_HEX=${randomBytes(32).toString('hex')}`,
    `MOCK_PAY_SECRET=${randomBytes(32).toString('hex')}`,
    `ADMIN_TOKEN=${randomBytes(32).toString('base64url')}`,
    '# 本文件与全部私钥只留服务器/本地 secrets 目录，永不进代码仓、永不进聊天',
].join('\n'));
console.log('keys generated in secrets/ (auth + entitlement Ed25519, phone keys, mock pay secret, admin token)');
