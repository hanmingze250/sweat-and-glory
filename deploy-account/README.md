# 江软新兴账号（jiangruan-account）

公司统一账号服务：账号＋密码认证、按 project 分开的订单与权益、服务端签名权益凭证、客服凭订单恢复。
只管人＋付费，**不存任何健康数据**。首个接入项目：大美丽（damei）。

## 本地运行

```bash
npm install
npm run keygen          # 生成 secrets/（两对 Ed25519 + 手机号/支付/管理员密钥）
cp .env.example .env    # 填 DATABASE_URL 与 secrets/generated-secrets.txt 中的值、密钥路径
npm run migrate
npm run build && npm start   # 监听 127.0.0.1:8388
npm test                # 自动化验收（自带嵌入式 PostgreSQL，无需预装数据库）
```

## 目录

- `src/` 服务源码（Fastify + PostgreSQL）：`routes/auth.ts` 认证与账号、`routes/commerce.ts` 订单/回调/权益、`routes/admin.ts` 客服后台
- `src/adapters/` 支付与短信适配层（v1：mock 支付启用；微信/支付宝骨架未配置；短信 Noop 预留）
- `migrations/` 数据库迁移（001：全表 + damei 项目与 Pro 价格种子 ¥28/原价 ¥48）
- `scripts/` keygen、逻辑备份、恢复演练、客服 CLI、生产硬化 SQL
- `deploy/` systemd 服务/备份定时器、nginx 子路径段、备份脚本
- `docs/接口契约-v1.0.md` 客户端联调契约定稿
- `test/account.test.ts` 验收测试（注册/锁定/回调幂等/权益隔离/恢复/改密/客服重置/手机绑定/注销/设备上限等）

## 安全要点

密码 Argon2id；密码、哈希、明文手机号永不写日志（Fastify 日志已脱敏配置）；手机号 AES-256-GCM 密文 + HMAC 检索哈希；权益凭证与登录令牌使用两对独立 Ed25519 密钥；私钥与全部密钥只在服务器 `.env`/`secrets/`（600 权限），不进代码仓。

## 购买信息零丢失

订单表只追加（代码无删除路径 + 生产执行 `scripts/harden.sql` 收回 DELETE 权限 + `order_events` 全程留痕）；每日备份（pg_dump + 逻辑备份双份，`deploy/backup.sh`，OSS 同步开关待建桶启用）；恢复演练 `npm run restore-drill`（从备份恢复临时库并按订单重建权益核对）；终极兜底为微信/支付宝商户平台交易记录对账回查。
