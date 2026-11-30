#!/bin/bash
# jiangruan-account stage2: install PostgreSQL, create role/db/system user
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq postgresql-16 unzip curl > /tmp/jr-apt.log 2>&1 || { echo "STAGE2 ABORT: apt failed"; tail -5 /tmp/jr-apt.log; exit 1; }
systemctl enable --now postgresql
id jiangruan >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin jiangruan
mkdir -p /opt/jiangruan-account/backups
if [ ! -f /opt/jiangruan-account/.dbpass ]; then
  head -c 24 /dev/urandom | base64 | tr -d '/+=' | head -c 32 > /opt/jiangruan-account/.dbpass
  chmod 600 /opt/jiangruan-account/.dbpass
fi
DBPASS=$(cat /opt/jiangruan-account/.dbpass)
su postgres -c "psql -v ON_ERROR_STOP=1" <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='jiangruan_account') THEN
    CREATE ROLE jiangruan_account LOGIN PASSWORD '${DBPASS}';
  ELSE
    ALTER ROLE jiangruan_account PASSWORD '${DBPASS}';
  END IF;
END \$\$;
SELECT 'role ok';
SQL
su postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='jiangruan_account'\"" | grep -q 1 || su postgres -c "createdb -O jiangruan_account jiangruan_account"
chown -R jiangruan:jiangruan /opt/jiangruan-account
echo "STAGE2 DONE"
