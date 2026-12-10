#!/bin/bash
# jiangruan-account-test stage1t: create isolated PG role/db + dirs for the TEST instance
# Production PG 16 is already installed (stage2 of prod); this stage only adds a
# dedicated role jiangruan_account_test + database jiangruan_account_test (same
# pattern as prod: role name == db name, db owned by the role, password in .dbpass).
# Touches nothing of production: no prod role/db/dir is modified.
set -e
DEST=/opt/jiangruan-account-test
[ "$DEST" != "/opt/jiangruan-account" ] || { echo "STAGE1T ABORT: DEST points at production"; exit 1; }
systemctl is-active --quiet postgresql || { echo "STAGE1T ABORT: postgresql not active"; exit 1; }
id jiangruan >/dev/null 2>&1 || { echo "STAGE1T ABORT: system user jiangruan missing (production not installed?)"; exit 1; }
mkdir -p "$DEST/backups" "$DEST/secrets"
if [ ! -f "$DEST/.dbpass" ]; then
  head -c 24 /dev/urandom | base64 | tr -d '/+=' | head -c 32 > "$DEST/.dbpass"
  chmod 600 "$DEST/.dbpass"
fi
DBPASS=$(cat "$DEST/.dbpass")
# DBPASS is [A-Za-z0-9] only (see generator above), safe to embed in SQL single quotes.
# Do NOT use psql :'var' here: variable interpolation does not happen inside the
# dollar-quoted DO body, which is exactly the 2026-12-10 stage1t failure.
if su postgres -c "psql -tAc \"SELECT 1 FROM pg_roles WHERE rolname='jiangruan_account_test'\"" | grep -q 1; then
  su postgres -c "psql -v ON_ERROR_STOP=1 -c \"ALTER ROLE jiangruan_account_test WITH LOGIN PASSWORD '$DBPASS'\""
else
  su postgres -c "psql -v ON_ERROR_STOP=1 -c \"CREATE ROLE jiangruan_account_test LOGIN PASSWORD '$DBPASS'\""
fi
if ! su postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='jiangruan_account_test'\"" | grep -q 1; then
  su postgres -c "createdb -O jiangruan_account_test jiangruan_account_test"
fi
su postgres -c "psql -v ON_ERROR_STOP=1 -c \"ALTER DATABASE jiangruan_account_test OWNER TO jiangruan_account_test\""
chown -R jiangruan:jiangruan "$DEST"
chmod 700 "$DEST/secrets"
echo "== verify =="
su postgres -c "psql -tAc \"SELECT datname, pg_get_userbyid(datdba) FROM pg_database WHERE datname='jiangruan_account_test'\""
PGPASSWORD="$DBPASS" psql -h 127.0.0.1 -U jiangruan_account_test -d jiangruan_account_test -tAc "SELECT 'test db login ok'"
echo "STAGE1T DONE"
