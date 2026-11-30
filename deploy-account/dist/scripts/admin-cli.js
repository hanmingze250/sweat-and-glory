/** 客服 CLI（与管理 API 同功能）：lookup / reset-password / grant，均走管理 API 以保证审计一致。
 * 用法：API_BASE=http://127.0.0.1:8388 ADMIN_TOKEN=... tsx scripts/admin-cli.ts lookup <orderNo>
 */
const base = process.env.API_BASE ?? 'http://127.0.0.1:8388';
const token = process.env.ADMIN_TOKEN;
if (!token)
    throw new Error('missing ADMIN_TOKEN');
const [cmd, ...args] = process.argv.slice(2);
const headers = { 'x-admin-token': token, 'content-type': 'application/json' };
let res;
if (cmd === 'lookup') {
    res = await fetch(`${base}/v1/admin/orders/${args[0]}`, { headers });
}
else if (cmd === 'reset-password' || cmd === 'grant') {
    const path = cmd === 'reset-password' ? 'reset-password' : 'grant';
    res = await fetch(`${base}/v1/admin/by-order/${path}`, {
        method: 'POST', headers, body: JSON.stringify({ orderNo: args[0], payPlatformNo: args[1] }),
    });
}
else {
    throw new Error('usage: lookup <orderNo> | reset-password <orderNo> <payPlatformNo> | grant <orderNo> <payPlatformNo>');
}
console.log(res.status, await res.text());
export {};
