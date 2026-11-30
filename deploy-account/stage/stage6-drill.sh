#!/bin/bash
# jiangruan-account stage6 v2: refresh restore-drill.js (owner fix), production backup + restore drill + print entitlement public key
set -e
cd /opt/jiangruan-account
curl -fsSL "https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@69a838a32d76c56f12cc25f4d43944a85fc7de47/deploy-account/dist/scripts/restore-drill.js" -o dist/scripts/restore-drill.js.tmp
echo "cb14bd33755adfb514cfd97e5eaf38db1f08cd6ea7a09663c511e01e350de518  dist/scripts/restore-drill.js.tmp" | sha256sum -c -
mv dist/scripts/restore-drill.js.tmp dist/scripts/restore-drill.js
chown jiangruan:jiangruan dist/scripts/restore-drill.js
set -a; . ./.env; set +a
node dist/scripts/backup.js
chown -R jiangruan:jiangruan backups
su postgres -s /bin/bash -c "cd /opt/jiangruan-account && DATABASE_URL='$DATABASE_URL' ADMIN_DATABASE_URL='postgres://postgres@/postgres?host=/var/run/postgresql' node dist/scripts/restore-drill.js"
echo "== entitlement public key =="
cat secrets/entitlement_public.pem
echo "STAGE6 DONE"
