import { SignJWT, jwtVerify } from 'jose';
export const ISSUER = 'jiangruan-account';
export async function signAccessToken(cfg, userId) {
    return new SignJWT({ typ: 'access' })
        .setProtectedHeader({ alg: 'EdDSA' })
        .setIssuer(ISSUER).setSubject(userId)
        .setIssuedAt().setExpirationTime(`${cfg.accessTokenTtlSec}s`)
        .sign(cfg.authPrivateKey);
}
export async function verifyAccessToken(cfg, token) {
    const { payload } = await jwtVerify(token, cfg.authPublicKey, { issuer: ISSUER, algorithms: ['EdDSA'] });
    if (payload.typ !== 'access' || !payload.sub)
        throw new Error('bad token');
    return payload.sub;
}
/** 权益凭证：独立密钥签发，客户端内置 entitlement 公钥离线验签。 */
export async function signEntitlementCredential(cfg, claims) {
    return new SignJWT({
        typ: 'entitlement', project: claims.project, isPro: claims.isPro, sourceOrderNo: claims.sourceOrderNo,
    })
        .setProtectedHeader({ alg: 'EdDSA' })
        .setIssuer(ISSUER).setSubject(claims.userId)
        .setIssuedAt().setExpirationTime(`${cfg.credentialTtlSec}s`)
        .sign(cfg.entitlementPrivateKey);
}
export async function verifyEntitlementCredential(cfg, token) {
    const { payload } = await jwtVerify(token, cfg.entitlementPublicKey, { issuer: ISSUER, algorithms: ['EdDSA'] });
    return payload;
}
