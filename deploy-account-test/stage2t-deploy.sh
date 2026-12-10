#!/bin/bash
# jiangruan-account-test stage2t: pull the SAME build as production (deploy-account
# pinned at the production commit ea626ea9), verify sha256 per file, install deps,
# generate TEST-ONLY keys, write .env (port 8399, test db, MOCK_PAY_SECRET fixed to
# the documented test value jr-test-mock-secret), migrate, harden, install systemd
# unit jiangruan-account-test, start, local health check.
# Production dir/service/db are never written by this script.
set -e
COMMIT=ea626ea915524b1d5fec1c0ade90ce86cca30fb2
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@${COMMIT}/deploy-account"
DEST=/opt/jiangruan-account-test
[ "$DEST" != "/opt/jiangruan-account" ] || { echo "STAGE2T ABORT: DEST points at production"; exit 1; }
[ -f "$DEST/.dbpass" ] || { echo "STAGE2T ABORT: $DEST/.dbpass missing, run stage1t first"; exit 1; }
mkdir -p "$DEST"
cat > /tmp/jr-test-manifest.txt <<'MANIFEST'
ed38fd52d9a05b46a7499f3ce5d983658b2e5daca1b9ed0c556481d4420b288e config/weak-passwords.txt
e46244d98f82b65fdd2019952b6981a1875cfe1fe6efd17ccb91e826a8421169 dist/scripts/admin-cli.js
e20853a77a75f01d34ac646a671cfc9191b4f1c9f396dde22e36bf4ba8cfe63d dist/scripts/keygen.js
843ef554d5005228c0d0b8da503ec8feadf3d840af14e7d1a17bfe0f88ebdc9f dist/src/adapters/payment.js
97251165fb5b1e3607c7fd29b9f748ffb9a0ba48b18055471d28fdcb4b1b4c9e dist/src/adapters/sms.js
c6fa9f0ee6f20d99dc8d233d502eb26f3cc5bbe512a8dfc8cfa070fedeaf051e dist/src/app.js
b8fe31734fd5ce96dd61b4fd58f3feae97374e6a435b6b90b973882f71d1f5a3 dist/src/config.js
b83f7c81362f625de2004a52560f6d8a3f6e811bf81ff313f73b2f02656311ad dist/src/db.js
a191e3bf2f69f811cf0150495cf8b1d1ad63d368a793163317244c98f3e6922b dist/src/lib/audit.js
b7bed9b1d79a59a5aad5c8c8f05772619d18cd88f114e1223b94ba64eae7bb49 dist/src/lib/crypto.js
271bba4a136b9fcc97d6d731dde8508d6368484670a423c660fe9e8219b5fbd5 dist/src/lib/password.js
2524aed2d4d02ab69f6a97da233156cfc743e454f1ec1105e02dbc7515e9d6ba dist/src/lib/tokens.js
6a63fac76acf12ce6605e7114df6bc78545970666fbf4bb5e2ca62ac017be4c6 dist/src/lib/users.js
7ed6a30138762fec6352c2678e1a3e6565818d6b53eb6fb40631854b41d15dc5 dist/src/migrate.js
487c04189f0030b2592c98940692dedea9693105c56ba182ad94619f0c655ed8 dist/src/routes/admin.js
e2ae6e885f5fe80aaae85d358c4402dd218c526364473f829372d564ab61822e dist/src/routes/auth.js
7161269512eba8dfa24eba0272a50eb9c99b45923527110cd865e7dfd62296d5 dist/src/routes/commerce.js
0f0f56b4746bc87e748c21ae4faafc7ea6d14c22b6379810c134634591b692b8 dist/src/server.js
9796a260f96cbbfad98b434cb8d0dc2a69e526d1ca30f9cd861d4de5a26accce migrations/001_init.sql
b19712b8e18fab782b1d2d455cff3e1c9f197c62be8a190a531b87142abc746b package-lock.json
186fd496b70fc1c6a3748f0fae235324442b876e4ce8f9033cd28d860f120cba package.json
52dcefcbe5ce3742bc490bdd38d5c5f14f753c9c537928db31b947aff09adb84 scripts/harden.sql
MANIFEST
cd "$DEST"
FAIL=0
while read -r hash rel; do
  mkdir -p "$(dirname "$rel")"
  curl -fsSL "$BASE/$rel" -o "$rel.tmp" || { echo "PULL FAIL $rel"; FAIL=1; break; }
  echo "$hash $rel.tmp" | sha256sum -c - >/dev/null 2>&1 || { echo "HASH FAIL $rel"; FAIL=1; break; }
  mv "$rel.tmp" "$rel"
done < /tmp/jr-test-manifest.txt
[ "$FAIL" = "0" ] || { echo "STAGE2T ABORT: pull/verify failed"; exit 1; }
echo "all files pulled and verified (same build as production @ $COMMIT)"
npm ci --omit=dev --registry https://registry.npmmirror.com > /tmp/jr-test-npm.log 2>&1 || npm ci --omit=dev >> /tmp/jr-test-npm.log 2>&1 || { echo "STAGE2T ABORT: npm ci failed"; tail -5 /tmp/jr-test-npm.log; exit 1; }
if [ ! -f secrets/generated-secrets.txt ]; then node dist/scripts/keygen.js; fi
DBPASS=$(cat .dbpass)
{
  echo "DATABASE_URL=postgres://jiangruan_account_test:${DBPASS}@127.0.0.1:5432/jiangruan_account_test"
  echo "PORT=8399"
  echo "HOST=127.0.0.1"
  echo "AUTH_PRIVATE_KEY_PATH=/opt/jiangruan-account-test/secrets/auth_private.pem"
  echo "AUTH_PUBLIC_KEY_PATH=/opt/jiangruan-account-test/secrets/auth_public.pem"
  echo "ENTITLEMENT_PRIVATE_KEY_PATH=/opt/jiangruan-account-test/secrets/entitlement_private.pem"
  echo "ENTITLEMENT_PUBLIC_KEY_PATH=/opt/jiangruan-account-test/secrets/entitlement_public.pem"
  grep -v '^#' secrets/generated-secrets.txt | grep -v '^MOCK_PAY_SECRET='
  echo "MOCK_PAY_SECRET=jr-test-mock-secret"
} > .env
chmod 600 .env
[ "$(grep -c '^MOCK_PAY_SECRET=' .env)" = "1" ] || { echo "STAGE2T ABORT: MOCK_PAY_SECRET not unique in .env"; exit 1; }
grep -q '^MOCK_PAY_SECRET=jr-test-mock-secret$' .env || { echo "STAGE2T ABORT: MOCK_PAY_SECRET is not the documented test value"; exit 1; }
chown -R jiangruan:jiangruan "$DEST"
su jiangruan -s /bin/bash -c "cd $DEST && node dist/src/migrate.js"
sed 's/jiangruan_account/jiangruan_account_test/g' scripts/harden.sql > /tmp/jr-harden-test.sql
su postgres -c "psql -v ON_ERROR_STOP=1 -d jiangruan_account_test -f /tmp/jr-harden-test.sql"
cat > /etc/systemd/system/jiangruan-account-test.service <<'UNIT'
[Unit]
Description=Jiangruan Account Service TEST (江软新兴账号联调实例)
After=network.target postgresql.service
Wants=postgresql.service

[Service]
Type=simple
User=jiangruan
WorkingDirectory=/opt/jiangruan-account-test
EnvironmentFile=/opt/jiangruan-account-test/.env
ExecStart=/usr/bin/node /opt/jiangruan-account-test/dist/src/server.js
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=/opt/jiangruan-account-test/backups

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now jiangruan-account-test
for i in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS http://127.0.0.1:8399/v1/health; then echo; echo "STAGE2T DONE"; exit 0; fi
  sleep 2
done
echo "STAGE2T ABORT: local health check failed"; journalctl -u jiangruan-account-test -n 20 --no-pager; exit 1
