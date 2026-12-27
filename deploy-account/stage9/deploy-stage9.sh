#!/bin/bash
# stage9: jiangruan-account deactivation completion deploy (commit 677f0be dist)
# usage: deploy-stage9.sh test|prod
# pulls 3 dist files from jsDelivr pinned commit, verifies sha256, backs up,
# installs, restarts the service, health-checks, auto-rolls-back on failure.
# prod phase additionally installs the daily sweep systemd timer and runs it once.
set -u
PHASE="${1:-}"
PIN="d1f469bbc212b28cf396e9c40bf415c27b89f343"
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@${PIN}/deploy-account/stage9"
H_USERS="458bb6883c0c1b17dcb4c83e9b22415d3b57f88a0ebcd39853a29b214ad8e69b"
H_AUTH="485c6d9d38e791d58197b4c4737f288ee7991f98cdfea10c45406fafdf2bc886"
H_SWEEP="493384c7fb3f168146c713ef61d89ad932022164eb44fbd1b02af17ba5768730"

if [ "$PHASE" = "test" ]; then
  DIR="/opt/jiangruan-account-test"; SVC="jiangruan-account-test"; PORT="8399"
elif [ "$PHASE" = "prod" ]; then
  DIR="/opt/jiangruan-account"; SVC="jiangruan-account"; PORT="8388"
else
  echo "STAGE9_BAD_PHASE"; exit 2
fi
echo "PHASE=$PHASE DIR=$DIR SVC=$SVC"

TMPD="$(mktemp -d)"
echo "PULLING:"
curl -sL "$BASE/users.js" -o "$TMPD/users.js" || { echo "STAGE9_PULL_FAILED users"; exit 1; }
curl -sL "$BASE/auth.js" -o "$TMPD/auth.js" || { echo "STAGE9_PULL_FAILED auth"; exit 1; }
curl -sL "$BASE/sweep-deactivations.js" -o "$TMPD/sweep-deactivations.js" || { echo "STAGE9_PULL_FAILED sweep"; exit 1; }
echo "$H_USERS  $TMPD/users.js" | sha256sum -c - || { echo "STAGE9_HASH_FAILED users"; exit 1; }
echo "$H_AUTH  $TMPD/auth.js" | sha256sum -c - || { echo "STAGE9_HASH_FAILED auth"; exit 1; }
echo "$H_SWEEP  $TMPD/sweep-deactivations.js" | sha256sum -c - || { echo "STAGE9_HASH_FAILED sweep"; exit 1; }
echo "PULL_AND_HASH_OK"

TS="$(date +%Y%m%d%H%M%S)"
BK="$DIR/backups/dist-pre-stage9-$TS"
mkdir -p "$BK"
cp -a "$DIR/dist/src/lib/users.js" "$BK/users.js"
cp -a "$DIR/dist/src/routes/auth.js" "$BK/auth.js"
HAD_SWEEP=0
if [ -f "$DIR/dist/scripts/sweep-deactivations.js" ]; then
  cp -a "$DIR/dist/scripts/sweep-deactivations.js" "$BK/sweep-deactivations.js"; HAD_SWEEP=1
fi
echo "BACKUP_AT=$BK HAD_SWEEP=$HAD_SWEEP"

rollback() {
  cp -a "$BK/users.js" "$DIR/dist/src/lib/users.js"
  cp -a "$BK/auth.js" "$DIR/dist/src/routes/auth.js"
  if [ "$HAD_SWEEP" = "1" ]; then
    cp -a "$BK/sweep-deactivations.js" "$DIR/dist/scripts/sweep-deactivations.js"
  else
    rm -f "$DIR/dist/scripts/sweep-deactivations.js"
  fi
  chown jiangruan:jiangruan "$DIR/dist/src/lib/users.js" "$DIR/dist/src/routes/auth.js" 2>/dev/null
  systemctl restart "$SVC"
  echo "STAGE9_ROLLED_BACK"
}

mkdir -p "$DIR/dist/scripts"
cp "$TMPD/users.js" "$DIR/dist/src/lib/users.js"
cp "$TMPD/auth.js" "$DIR/dist/src/routes/auth.js"
cp "$TMPD/sweep-deactivations.js" "$DIR/dist/scripts/sweep-deactivations.js"
chown jiangruan:jiangruan "$DIR/dist/src/lib/users.js" "$DIR/dist/src/routes/auth.js" "$DIR/dist/scripts/sweep-deactivations.js"
chmod 644 "$DIR/dist/src/lib/users.js" "$DIR/dist/src/routes/auth.js" "$DIR/dist/scripts/sweep-deactivations.js"
echo "INSTALLED_HASHES:"
sha256sum "$DIR/dist/src/lib/users.js" "$DIR/dist/src/routes/auth.js" "$DIR/dist/scripts/sweep-deactivations.js"

systemctl restart "$SVC"
OK=0
for i in $(seq 1 15); do
  sleep 1
  if curl -s "http://127.0.0.1:$PORT/v1/health" | grep -q '"ok"'; then OK=1; break; fi
done
if [ "$OK" != "1" ]; then
  echo "STAGE9_HEALTH_FAILED"
  rollback
  exit 1
fi
echo "HEALTH_OK_AFTER_RESTART"

if [ "$PHASE" = "prod" ]; then
  NODE_BIN="$(systemctl show jiangruan-account -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p' | head -1)"
  if [ -z "$NODE_BIN" ] || [ ! -x "$NODE_BIN" ]; then NODE_BIN="$(command -v node || true)"; fi
  echo "NODE_BIN=$NODE_BIN"
  if [ -z "$NODE_BIN" ]; then
    echo "STAGE9_TIMER_SKIPPED_NO_NODE"
  else
    cat > /etc/systemd/system/jiangruan-sweep-deactivations.service <<EOF
[Unit]
Description=Jiangruan account deactivation daily sweep
After=network.target postgresql.service

[Service]
Type=oneshot
User=jiangruan
WorkingDirectory=/opt/jiangruan-account
EnvironmentFile=/opt/jiangruan-account/.env
ExecStart=$NODE_BIN /opt/jiangruan-account/dist/scripts/sweep-deactivations.js
EOF
    cat > /etc/systemd/system/jiangruan-sweep-deactivations.timer <<'EOF'
[Unit]
Description=Run deactivation sweep daily

[Timer]
OnCalendar=*-*-* 04:15:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
    systemctl daemon-reload
    systemctl enable --now jiangruan-sweep-deactivations.timer
    echo "TIMER_STATE:"
    systemctl is-enabled jiangruan-sweep-deactivations.timer
    systemctl is-active jiangruan-sweep-deactivations.timer
    echo "SWEEP_RUN_ONCE:"
    systemctl start jiangruan-sweep-deactivations.service
    echo "SWEEP_EXIT_STATUS:"
    systemctl show jiangruan-sweep-deactivations.service -p ExecMainStatus --value
    journalctl -u jiangruan-sweep-deactivations.service -n 5 --no-pager | grep -E "sweep-deactivations|finalized" || echo "no_sweep_line_in_journal"
  fi
fi

echo "STAGE9_${PHASE}_OK"
