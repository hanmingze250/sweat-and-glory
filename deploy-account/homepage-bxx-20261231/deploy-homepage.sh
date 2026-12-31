#!/usr/bin/env bash
# deploy-homepage.sh — add the Frescito product card to the jiangruansoft.com homepage (2026-12-31)
# Guarded: aborts unless the live index.html still matches the known maintenance source hash.
set -u
COMMIT=161ec65a625f37b682592143c871534912f6d737
REL=deploy-account/homepage-bxx-20261231
JSD="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@$COMMIT/$REL"
RAW="https://raw.githubusercontent.com/hanmingze250/sweat-and-glory/$COMMIT/$REL"
SITE=/var/www/html
OLD_SHA=86107f0264dbb60780c37cff1fc9a0e43cb8fae24bb5731552afa93d790a69ce
STAGE=/tmp/homepage-stage
rm -rf "$STAGE"; mkdir -p "$STAGE"
fetch() { curl -fsSL -m 120 "$JSD/$1" -o "$2" 2>/dev/null || curl -fsSL -m 120 "$RAW/$1" -o "$2"; }
fetch manifest.sha256 "$STAGE/manifest.sha256" || { echo FETCH_MANIFEST_FAILED; exit 1; }
fetch index.html.b64 "$STAGE/index.html.b64" || { echo FETCH_PAYLOAD_FAILED; exit 1; }
base64 -d "$STAGE/index.html.b64" > "$STAGE/index.html" || { echo DECODE_FAILED; exit 1; }
cd "$STAGE" && sha256sum -c manifest.sha256 || { echo PRECHECK_FAILED; exit 1; }
echo PRECHECK_OK
CUR_SHA=$(sha256sum "$SITE/index.html" | awk '{print $1}')
if [ "$CUR_SHA" != "$OLD_SHA" ]; then echo "OLD_MISMATCH live=$CUR_SHA"; exit 1; fi
echo OLD_MATCH_OK
cp -a "$SITE/index.html" "/root/index.html.bak-20261231" || { echo BACKUP_FAILED; exit 1; }
install -m 644 "$STAGE/index.html" "$SITE/index.html"
cd "$SITE" && sha256sum -c "$STAGE/manifest.sha256" || { echo POSTCHECK_FAILED; exit 1; }
echo POSTCHECK_OK
echo "PAGE_HTTP=$(curl -s -o /dev/null -w '%{http_code}' -m 15 https://jiangruansoft.com/)"
echo "FRESCITO_MENTIONS=$(curl -fsSL -m 15 https://jiangruansoft.com/ | grep -c 'Frescito')"
echo "BX_MENTIONS=$(curl -fsSL -m 15 https://jiangruansoft.com/ | grep -c '冰小鲜')"
echo HOMEPAGE_DEPLOY_DONE
