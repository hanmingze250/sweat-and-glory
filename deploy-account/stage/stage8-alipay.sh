#!/bin/bash
# jiangruan-account stage8: production alipay wiring update (ONE-SHOT, with rollback).
# Pulls 4 dist files pinned at transit commit cd291111 (alipay.js NEW + app/config/commerce
# changed; source jiangruan-account@0339006, local tests 24/24), verifies sha256 per file,
# probes that the production alipay key files parse BEFORE touching anything, backs up the
# replaced files + .env, installs, appends ALIPAY_* to .env, restarts jiangruan-account,
# then local + public smoke. Any failure after the swap restores the backup and restarts.
# Does not touch the website files, /verify, /health relay, the test instance, or any DB data.
set -u
COMMIT=cd2911118322c4bf78a28220b2855469a50e08ca
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@${COMMIT}/deploy-account"
DEST=/opt/jiangruan-account
TS=$(date +%Y%m%d%H%M%S)
BK="$DEST/backups/dist-pre-alipay-$TS"
FILES="dist/src/adapters/alipay.js dist/src/app.js dist/src/config.js dist/src/routes/commerce.js"
fail() { echo "STAGE8 ABORT: $1"; exit 1; }

echo "== pre-probe: production alipay key files must parse =="
[ -f "$DEST/secrets/alipay-app-private-pkcs8.pem" ] || fail "alipay private key file missing"
[ -f "$DEST/secrets/alipay-public-key.pem" ] || fail "alipay public key file missing"
node -e "const c=require('crypto'),f=require('fs');c.createPrivateKey(f.readFileSync('$DEST/secrets/alipay-app-private-pkcs8.pem','utf8'));c.createPublicKey(f.readFileSync('$DEST/secrets/alipay-public-key.pem','utf8'));console.log('alipay keys parse ok');" || fail "alipay key parse failed"

echo "== pull + verify =="
mkdir -p /tmp/jr-stage8
cat > /tmp/jr-stage8/manifest.txt <<'MANIFEST'
968257ac7a8854d02a1eda533bd8e506e6b1445a4a1f42cde40bd25e33b9a28f dist/src/adapters/alipay.js
c45d92c849798f3efcc25a87d90defbdd6cd917e3608753c2d5f401236526a27 dist/src/app.js
1dcda3090fa6cd2df5bf9330577eee460c20d3fb62f1b83c9b6508208c1a8f83 dist/src/config.js
b773916ed1c3f7b00569fb854dfcd181f5381ee4f01e7fd262e626873a5948dc dist/src/routes/commerce.js
MANIFEST
while read -r hash rel; do
  curl -fsSL "$BASE/$rel" -o "/tmp/jr-stage8/$(echo "$rel" | tr '/' '_')" || fail "pull $rel"
  echo "$hash  /tmp/jr-stage8/$(echo "$rel" | tr '/' '_')" | sha256sum -c - >/dev/null || fail "hash $rel"
done < /tmp/jr-stage8/manifest.txt
echo "all 4 files pulled and verified"

echo "== backup current =="
mkdir -p "$BK/dist/src/routes" "$BK/dist/src/adapters"
for rel in dist/src/app.js dist/src/config.js dist/src/routes/commerce.js; do cp -a "$DEST/$rel" "$BK/$rel"; done
[ -f "$DEST/dist/src/adapters/alipay.js" ] && cp -a "$DEST/dist/src/adapters/alipay.js" "$BK/dist/src/adapters/alipay.js" || touch "$BK/alipay.js.absent"
cp -a "$DEST/.env" "$BK/.env"
echo "backup at $BK"

rollback() {
  echo "STAGE8 FAILED after swap: rolling back from $BK"
  for rel in dist/src/app.js dist/src/config.js dist/src/routes/commerce.js; do cp -a "$BK/$rel" "$DEST/$rel"; done
  if [ -f "$BK/alipay.js.absent" ]; then rm -f "$DEST/dist/src/adapters/alipay.js"; else cp -a "$BK/dist/src/adapters/alipay.js" "$DEST/dist/src/adapters/alipay.js"; fi
  cp -a "$BK/.env" "$DEST/.env"
  chown -R jiangruan:jiangruan "$DEST/dist" "$DEST/.env"
  systemctl restart jiangruan-account || true
  echo "rolled back; service restart attempted"
}
trap rollback ERR

echo "== install =="
while read -r hash rel; do
  mkdir -p "$DEST/$(dirname "$rel")"
  cp "/tmp/jr-stage8/$(echo "$rel" | tr '/' '_')" "$DEST/$rel"
done < /tmp/jr-stage8/manifest.txt
chown -R jiangruan:jiangruan "$DEST/dist"

echo "== .env: set ALIPAY_* =="
grep -v '^ALIPAY_' "$DEST/.env" > /tmp/jr-stage8/env.new
cat >> /tmp/jr-stage8/env.new <<'EOF'
ALIPAY_APP_ID=2021007126639379
ALIPAY_PRIVATE_KEY_PATH=/opt/jiangruan-account/secrets/alipay-app-private-pkcs8.pem
ALIPAY_PUBLIC_KEY_PATH=/opt/jiangruan-account/secrets/alipay-public-key.pem
ALIPAY_NOTIFY_URL=https://jiangruansoft.com/account/v1/payments/alipay/callback
EOF
chmod 600 /tmp/jr-stage8/env.new
chown jiangruan:jiangruan /tmp/jr-stage8/env.new
mv /tmp/jr-stage8/env.new "$DEST/.env"
grep -c '^ALIPAY_' "$DEST/.env" | grep -q '^4$' || fail "ALIPAY_ lines != 4"

echo "== restart + local health =="
systemctl restart jiangruan-account
OK=0
for i in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS http://127.0.0.1:8388/v1/health; then echo; OK=1; break; fi
  sleep 2
done
[ "$OK" = "1" ] || fail "local health check failed"
systemctl is-active jiangruan-account | grep -q '^active$' || fail "service not active"

echo "== public smoke =="
curl -fsS https://jiangruansoft.com/account/v1/health; echo
CODE=$(curl -s -o /dev/null -w "%{http_code}" https://jiangruansoft.com/account/v1/captcha)
[ "$CODE" = "200" ] || fail "public captcha http $CODE"
echo "public captcha 200 ok"
CODE=$(curl -s -o /dev/null -w "%{http_code}" https://jiangruansoft.com/account/v1/me)
[ "$CODE" = "401" ] || fail "public /me expected 401 got $CODE"
echo "unauthenticated /me 401 ok"
CODE=$(curl -s -o /dev/null -w "%{http_code}" https://jiangruansoft.com/)
[ "$CODE" = "200" ] || fail "site root http $CODE"
echo "site root 200 ok"
curl -fsS https://jiangruansoft.com/health; echo
curl -fsS https://jiangruansoft.com/account-test/v1/health; echo
echo "== journal tail =="
journalctl -u jiangruan-account -n 8 --no-pager | tail -8
trap - ERR
echo "STAGE8 DONE (backup: $BK)"
