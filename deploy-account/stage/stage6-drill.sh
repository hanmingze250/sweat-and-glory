#!/bin/bash
# jiangruan-account stage6: production backup + restore drill + print entitlement public key
set -e
cd /opt/jiangruan-account
set -a; . ./.env; set +a
node dist/scripts/backup.js
chown -R jiangruan:jiangruan backups
su postgres -s /bin/bash -c "cd /opt/jiangruan-account && DATABASE_URL='$DATABASE_URL' ADMIN_DATABASE_URL='postgres://postgres@/postgres?host=/var/run/postgresql' node dist/scripts/restore-drill.js"
echo "== entitlement public key =="
cat secrets/entitlement_public.pem
echo "STAGE6 DONE"
