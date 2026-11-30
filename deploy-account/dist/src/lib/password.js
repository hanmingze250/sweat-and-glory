import argon2 from 'argon2';
/** Argon2id，OWASP 参数（m=19MiB, t=2, p=1）。密码与哈希永不写日志。 */
export const hashPassword = (pw) => argon2.hash(pw, { type: argon2.argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1 });
export const verifyPassword = (hash, pw) => argon2.verify(hash, pw).catch(() => false);
const SEQUENCES = ['0123456789', '9876543210', 'abcdefghijklmnopqrstuvwxyz', 'zyxwvutsrqponmlkjihgfedcba', 'qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
export function checkPasswordStrength(pw, accountNameLower, dict) {
    if (pw.length < 10)
        return { ok: false, reason: '密码至少 10 位' };
    if (pw.length > 64)
        return { ok: false, reason: '密码最长 64 位' };
    const lower = pw.toLowerCase();
    if (dict.has(lower))
        return { ok: false, reason: '该密码太常见，请换一个' };
    if (/^\d+$/.test(pw))
        return { ok: false, reason: '密码不能是纯数字' };
    if (/^(.)\1+$/.test(pw))
        return { ok: false, reason: '密码不能是重复字符' };
    if (lower === accountNameLower)
        return { ok: false, reason: '密码不能与账号名相同' };
    if (/(19|20)\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])/.test(pw))
        return { ok: false, reason: '密码不能包含生日日期' };
    for (const seq of SEQUENCES) {
        for (let i = 0; i + 6 <= seq.length; i++) {
            if (lower.includes(seq.slice(i, i + 6)))
                return { ok: false, reason: '密码不能包含连续序列' };
        }
    }
    return { ok: true };
}
export const ACCOUNT_NAME_RE = /^[A-Za-z][A-Za-z0-9_]{3,23}$/;
export const RESERVED_NAMES = new Set(['admin', 'jiangruan', 'official', 'system', 'root', 'support', 'service', 'kefu']);
