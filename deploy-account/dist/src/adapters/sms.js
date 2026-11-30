export class NoopSmsSender {
    enabled = false;
    async sendCode() {
        return { sent: false, reason: '短信通道未启用（v1 预留）' };
    }
}
