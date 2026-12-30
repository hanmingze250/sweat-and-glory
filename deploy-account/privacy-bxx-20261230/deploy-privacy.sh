#!/usr/bin/env bash
# deploy-privacy.sh — update privacy-bingxiaoxian.html on jiangruansoft.com (2026-12-30)
# Adds the Google Drive / Google user data section required by OAuth brand verification.
set -u
COMMIT=753d1dcfef03ed6b662ec6f5c8d83515e2d12510
REL=deploy-account/privacy-bxx-20261230
JSD="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@$COMMIT/$REL"
RAW="https://raw.githubusercontent.com/hanmingze250/sweat-and-glory/$COMMIT/$REL"
SITE=/var/www/html
STAGE=/tmp/privacy-stage
rm -rf "$STAGE"; mkdir -p "$STAGE"
fetch() { curl -fsSL -m 120 "$JSD/$1" -o "$2" 2>/dev/null || curl -fsSL -m 120 "$RAW/$1" -o "$2"; }
fetch manifest.sha256 "$STAGE/manifest.sha256" || { echo FETCH_MANIFEST_FAILED; exit 1; }
fetch privacy-bingxiaoxian.html.b64 "$STAGE/privacy-bingxiaoxian.html.b64" || { echo FETCH_PAYLOAD_FAILED; exit 1; }
base64 -d "$STAGE/privacy-bingxiaoxian.html.b64" > "$STAGE/privacy-bingxiaoxian.html" || { echo DECODE_FAILED; exit 1; }
cd "$STAGE" && sha256sum -c manifest.sha256 || { echo PRECHECK_FAILED; exit 1; }
echo PRECHECK_OK
cp -a "$SITE/privacy-bingxiaoxian.html" "/root/privacy-bingxiaoxian.bak-20261230" 2>/dev/null || true
install -m 644 "$STAGE/privacy-bingxiaoxian.html" "$SITE/privacy-bingxiaoxian.html"
cd "$SITE" && sha256sum -c "$STAGE/manifest.sha256" || { echo POSTCHECK_FAILED; exit 1; }
echo POSTCHECK_OK
echo "PAGE_HTTP=$(curl -s -o /dev/null -w '%{http_code}' -m 15 https://jiangruansoft.com/privacy-bingxiaoxian.html)"
echo "DRIVE_MENTIONS=$(curl -fsSL -m 15 https://jiangruansoft.com/privacy-bingxiaoxian.html | grep -c 'Google Drive')"
echo PRIVACY_DEPLOY_DONE
