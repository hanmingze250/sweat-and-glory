#!/bin/bash
set -euo pipefail
SECRETS_DIR=/opt/jiangruan-account/secrets
PRIV="$SECRETS_DIR/alipay-app-private-pkcs8.pem"
PUB="$SECRETS_DIR/alipay-app-public.pem"
if [ -e "$PRIV" ]; then echo "ABORT: private key already exists, refusing to overwrite"; exit 1; fi
mkdir -p "$SECRETS_DIR"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$PRIV" 2>/dev/null
openssl pkey -in "$PRIV" -pubout -out "$PUB" 2>/dev/null
chown jiangruan:jiangruan "$PRIV" "$PUB"
chmod 600 "$PRIV"
chmod 644 "$PUB"
echo "== ALIPAY_APP_PUBLIC_KEY_BEGIN =="
grep -v -- "-----" "$PUB" | tr -d '\n'; echo
echo "== ALIPAY_APP_PUBLIC_KEY_END =="
ls -la "$SECRETS_DIR"
echo "KEYGEN DONE"
