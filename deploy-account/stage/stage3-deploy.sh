#!/bin/bash
# jiangruan-account stage3 v2: pull package via jsDelivr (pinned commit), verify sha256 per file, install, start
set -e
COMMIT=98e3af638a1b3107b614746a405a0fb9b8112791
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@${COMMIT}/deploy-account"
DEST=/opt/jiangruan-account
mkdir -p "$DEST"
cat > /tmp/jr-manifest.txt <<'MANIFEST'
525846bded499092b840212200b67c7aa2ab12df2a6cd8083226c0c7bf2e9649  README.md
ed38fd52d9a05b46a7499f3ce5d983658b2e5daca1b9ed0c556481d4420b288e  config/weak-passwords.txt
a881add7bbd15b5dd9a27ad483377d91252e29c1f6bfe51243718a6e2c05b2a2  deploy/backup.sh
1d858539bfd3501400d1338c1e35015f90a988799dd477c667e2d2e816156328  deploy/jiangruan-account-backup.service
17edac85d787b62fbb38dd0230f52221483de472ae078a8fb90011a5a6e373f6  deploy/jiangruan-account-backup.timer
78386da8a059fa8c08012a735d3f1a44466386bdf7f8fc43ad2693e7330bd1d4  deploy/jiangruan-account.service
b5293df97ed95357db5abf576c6df09551cafbcce1fde7c108ae8b774655a6ae  deploy/nginx-account-location.conf
e46244d98f82b65fdd2019952b6981a1875cfe1fe6efd17ccb91e826a8421169  dist/scripts/admin-cli.js
42ae1159b27e26a9f2ba33b633945094280b9fc136aaae1376a85e5be5c1a3e6  dist/scripts/backup.js
e20853a77a75f01d34ac646a671cfc9191b4f1c9f396dde22e36bf4ba8cfe63d  dist/scripts/keygen.js
5830e8bc63d6ecfeb0e38d216614b50af71ac607d7d8ae7ad6b808b0375b851c  dist/scripts/restore-drill.js
843ef554d5005228c0d0b8da503ec8feadf3d840af14e7d1a17bfe0f88ebdc9f  dist/src/adapters/payment.js
97251165fb5b1e3607c7fd29b9f748ffb9a0ba48b18055471d28fdcb4b1b4c9e  dist/src/adapters/sms.js
eec81ae65a84c669e9ab94895478bc8b4327cb9cdbc3fdd695d183c7a797afb9  dist/src/app.js
b8fe31734fd5ce96dd61b4fd58f3feae97374e6a435b6b90b973882f71d1f5a3  dist/src/config.js
b83f7c81362f625de2004a52560f6d8a3f6e811bf81ff313f73b2f02656311ad  dist/src/db.js
a191e3bf2f69f811cf0150495cf8b1d1ad63d368a793163317244c98f3e6922b  dist/src/lib/audit.js
b7bed9b1d79a59a5aad5c8c8f05772619d18cd88f114e1223b94ba64eae7bb49  dist/src/lib/crypto.js
271bba4a136b9fcc97d6d731dde8508d6368484670a423c660fe9e8219b5fbd5  dist/src/lib/password.js
2524aed2d4d02ab69f6a97da233156cfc743e454f1ec1105e02dbc7515e9d6ba  dist/src/lib/tokens.js
6a63fac76acf12ce6605e7114df6bc78545970666fbf4bb5e2ca62ac017be4c6  dist/src/lib/users.js
7ed6a30138762fec6352c2678e1a3e6565818d6b53eb6fb40631854b41d15dc5  dist/src/migrate.js
487c04189f0030b2592c98940692dedea9693105c56ba182ad94619f0c655ed8  dist/src/routes/admin.js
e2ae6e885f5fe80aaae85d358c4402dd218c526364473f829372d564ab61822e  dist/src/routes/auth.js
7161269512eba8dfa24eba0272a50eb9c99b45923527110cd865e7dfd62296d5  dist/src/routes/commerce.js
0f0f56b4746bc87e748c21ae4faafc7ea6d14c22b6379810c134634591b692b8  dist/src/server.js
9796a260f96cbbfad98b434cb8d0dc2a69e526d1ca30f9cd861d4de5a26accce  migrations/001_init.sql
b19712b8e18fab782b1d2d455cff3e1c9f197c62be8a190a531b87142abc746b  package-lock.json
186fd496b70fc1c6a3748f0fae235324442b876e4ce8f9033cd28d860f120cba  package.json
52dcefcbe5ce3742bc490bdd38d5c5f14f753c9c537928db31b947aff09adb84  scripts/harden.sql
MANIFEST
cd "$DEST"
FAIL=0
while read -r hash rel; do
  mkdir -p "$(dirname "$rel")"
  curl -fsSL "$BASE/$rel" -o "$rel.tmp" || { echo "PULL FAIL $rel"; FAIL=1; break; }
  echo "$hash  $rel.tmp" | sha256sum -c - >/dev/null 2>&1 || { echo "HASH FAIL $rel"; FAIL=1; break; }
  mv "$rel.tmp" "$rel"
done < /tmp/jr-manifest.txt
[ "$FAIL" = "0" ] || { echo "STAGE3 ABORT: pull/verify failed"; exit 1; }
echo "all files pulled and verified"
rm -rf dist/secrets
npm ci --omit=dev --registry https://registry.npmmirror.com > /tmp/jr-npm.log 2>&1 || npm ci --omit=dev >> /tmp/jr-npm.log 2>&1 || { echo "STAGE3 ABORT: npm ci failed"; tail -5 /tmp/jr-npm.log; exit 1; }
if [ ! -f secrets/generated-secrets.txt ]; then node dist/scripts/keygen.js; fi
DBPASS=$(cat .dbpass)
if [ ! -f .env ]; then
  { echo "DATABASE_URL=postgres://jiangruan_account:${DBPASS}@127.0.0.1:5432/jiangruan_account"
    echo "PORT=8388"; echo "HOST=127.0.0.1"
    echo "AUTH_PRIVATE_KEY_PATH=/opt/jiangruan-account/secrets/auth_private.pem"
    echo "AUTH_PUBLIC_KEY_PATH=/opt/jiangruan-account/secrets/auth_public.pem"
    echo "ENTITLEMENT_PRIVATE_KEY_PATH=/opt/jiangruan-account/secrets/entitlement_private.pem"
    echo "ENTITLEMENT_PUBLIC_KEY_PATH=/opt/jiangruan-account/secrets/entitlement_public.pem"
    grep -v '^#' secrets/generated-secrets.txt
  } > .env
  chmod 600 .env
fi
chown -R jiangruan:jiangruan "$DEST"
su jiangruan -s /bin/bash -c "cd $DEST && node dist/src/migrate.js"
su postgres -c "psql -d jiangruan_account -f $DEST/scripts/harden.sql"
cp deploy/jiangruan-account.service deploy/jiangruan-account-backup.service deploy/jiangruan-account-backup.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now jiangruan-account
systemctl enable --now jiangruan-account-backup.timer
for i in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS http://127.0.0.1:8388/v1/health; then echo; echo "STAGE3 DONE"; exit 0; fi
  sleep 2
done
echo "STAGE3 ABORT: local health check failed"; journalctl -u jiangruan-account -n 20 --no-pager; exit 1
