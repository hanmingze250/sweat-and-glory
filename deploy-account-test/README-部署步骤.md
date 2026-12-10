# 江软新兴账号 · 隔离测试实例部署步骤（account-test）

契约 v1.1 §8 的联调实例：与生产同机隔离部署。**本包只含部署脚本与说明，执行在服务器侧经阿里云命令助手逐阶段进行；每阶段先停点核对再进下一阶段（有失败先停）。**

## 规格（与生产对照）

| 项 | 生产 | 测试实例 |
|---|---|---|
| 目录 | /opt/jiangruan-account | /opt/jiangruan-account-test |
| systemd | jiangruan-account | jiangruan-account-test |
| 端口 | 127.0.0.1:8388 | 127.0.0.1:8399 |
| PG 库/角色 | jiangruan_account | jiangruan_account_test（独立角色、独立密码 .dbpass） |
| nginx | location /account/ | 新增 location /account-test/（其余段不动） |
| 对外地址 | https://jiangruansoft.com/account/v1 | https://jiangruansoft.com/account-test/v1 |
| 代码 | deploy-account @ ea626ea9 | **同一提交同一批文件**（stage2t 内嵌生产 manifest 哈希） |
| 密钥 | 服务器 keygen | 服务器 keygen 另生成（与生产互不共用） |
| MOCK_PAY_SECRET | 服务器随机值（永不下发） | **jr-test-mock-secret**（契约文档化测试值，stage2t 写死并断言） |
| 备份定时器 | 有（含 OSS） | 无（测试数据不备份） |

红线：任何阶段不得写生产目录 /opt/jiangruan-account、不得动生产库 jiangruan_account、不得改官网与 /verify、/health、/account/ 现有 nginx 段。脚本内已加 DEST 断言与生产回归检查。

## 0. 先把脚本取到服务器并验哈希

本包已推到 GitHub 公开仓 `hanmingze250/sweat-and-glory` 的 `deploy-account-test/`（提交哈希见完工回报）。在命令助手里逐个拉取并校验（哈希以完工回报里的 SHA-256 为准）：

```bash
COMMIT=<deploy-account-test 的提交哈希>
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@${COMMIT}/deploy-account-test"
cd /tmp
for f in stage1t-db.sh stage2t-deploy.sh stage3t-nginx.sh stage4t-smoke.sh; do
  curl -fsSL "$BASE/$f" -o "$f"
done
sha256sum stage1t-db.sh stage2t-deploy.sh stage3t-nginx.sh stage4t-smoke.sh
# 四行哈希与完工回报逐一对齐才继续；任一对不上停下回报，不要执行
```

## 1. stage1t-db.sh — 建测试库与角色

命令：`bash /tmp/stage1t-db.sh`
预期输出尾部：

```
jiangruan_account_test|jiangruan_account_test
test db login ok
STAGE1T DONE
```

失败停点：`postgresql not active` / psql 报错即停。脚本幂等：.dbpass 已存在则复用，角色已存在则只对齐密码。

## 2. stage2t-deploy.sh — 拉代码、装依赖、写 .env、起服务

命令：`bash /tmp/stage2t-deploy.sh`
预期输出尾部：

```
all files pulled and verified (same build as production @ ea626ea9…)
{"service":"江软新兴账号",…,"status":"ok"}   ← 127.0.0.1:8399/v1/health
STAGE2T DONE
```

要点：代码从生产中转包 `deploy-account` 钉提交 ea626ea9 拉取、逐文件 SHA-256 校验（与生产同一构建）；.env 每次完整重写，断言 MOCK_PAY_SECRET 恰一行且为 jr-test-mock-secret；harden.sql 经 sed 换角色名后对测试库执行（生产文件不动）。
失败停点：`PULL FAIL` / `HASH FAIL` / `npm ci failed` / 健康检查失败（脚本会打印 jiangruan-account-test 最近 20 行日志）——任一出现即停、原文回报。

## 3. stage3t-nginx.sh — 新增 /account-test/ 段

命令：`bash /tmp/stage3t-nginx.sh`
预期输出尾部：公网 test health JSON、`captcha` 行 `200`、生产 /account/ health JSON、站点 `200`、/health 原样，最后 `STAGE3T DONE`。
机制：改前备份为 `default.bak-jrtest-<时间戳>`；插入锚点为 jiangruansoft.com 的 server_name 行后；`nginx -t` 不过自动回滚并报错停下。已存在该段时跳过插入、只做检查。

## 4. stage4t-smoke.sh — 冒烟与交付物

命令：`bash /tmp/stage4t-smoke.sh`
预期：两服务均 active；本地与公网 health ok、captcha 200、未登录 /v1/me 回 401；测试库 users 计数（应为 0 或联调数据）；生产回归全过；最后 `STAGE4T DONE`。
交付物：输出里 `TEST_ENTITLEMENT_PUBLIC_KEY_BEGIN/END` 之间的**测试实例 entitlement 公钥**要带回给客户端轮——联调构建验签测试凭证用的是这把，与生产公钥不同，勿混。

## 5. 收尾

- 在国内线对话通知：测试实例已启用，baseURL = `https://jiangruansoft.com/account-test/v1`。
- 联调模拟回调（客户端侧执行）：`BASE_URL=https://jiangruansoft.com/account-test MOCK_PAY_SECRET=jr-test-mock-secret npx tsx scripts/mock-pay.ts <orderNo> [platformNo] [amountCents]`。
- 下线测试实例（如需）：`systemctl disable --now jiangruan-account-test`，删 nginx /account-test/ 段后 reload，`dropdb jiangruan_account_test` 前先确认无未结联调。
