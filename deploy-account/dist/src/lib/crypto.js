import { createCipheriv, createDecipheriv, createHash, createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
export const sha256hex = (s) => createHash('sha256').update(s).digest('hex');
export function hmacHex(key, data) {
    return createHmac('sha256', key).update(data).digest('hex');
}
export function safeEqual(a, b) {
    const ba = Buffer.from(a);
    const bb = Buffer.from(b);
    return ba.length === bb.length && timingSafeEqual(ba, bb);
}
/** 手机号 AES-256-GCM 加密存库；检索用 HMAC 哈希，不存明文。 */
export function encryptPhone(encKey, phone) {
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', encKey, iv);
    const ct = Buffer.concat([cipher.update(phone, 'utf8'), cipher.final()]);
    const tag = cipher.getAuthTag();
    return [iv, tag, ct].map((b) => b.toString('base64')).join('.');
}
export function decryptPhone(encKey, stored) {
    const [iv, tag, ct] = stored.split('.').map((p) => Buffer.from(p, 'base64'));
    const decipher = createDecipheriv('aes-256-gcm', encKey, iv);
    decipher.setAuthTag(tag);
    return Buffer.concat([decipher.update(ct), decipher.final()]).toString('utf8');
}
export const phoneHash = (hmacKey, phone) => hmacHex(hmacKey, `phone:${phone}`);
export const newToken = () => randomBytes(32).toString('base64url');
export function maskPhone(phone) {
    return phone.replace(/^(\d{3})\d{4}(\d{4})$/, '$1****$2');
}
