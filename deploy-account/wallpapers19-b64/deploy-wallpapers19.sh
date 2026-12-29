#!/usr/bin/env bash
# deploy-wallpapers19.sh — delta deploy: wallpapers 12 -> 19 on jiangruansoft.com
# Pulls base64 payloads from jsDelivr (pinned commit), falls back to GitHub raw.
# Verifies every file against manifest19.sha256 before and after placing.
set -u
COMMIT=dfed689954fe90f0c163cfb0f1842d43d692005a
REL=deploy-account/wallpapers19-b64
JSD="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@$COMMIT/$REL"
RAW="https://raw.githubusercontent.com/hanmingze250/sweat-and-glory/$COMMIT/$REL"
SITE=/var/www/html/wallpapers
STAGE=/tmp/wp19-stage
rm -rf "$STAGE"; mkdir -p "$STAGE/assets"
fetch() { # $1 = remote name, $2 = local path
  curl -fsSL -m 120 "$JSD/$1" -o "$2" 2>/dev/null || curl -fsSL -m 120 "$RAW/$1" -o "$2"
}
fetch manifest19.sha256 "$STAGE/manifest19.sha256" || { echo FETCH_MANIFEST_FAILED; exit 1; }
FILES="index.html.b64 assets_13-coffee-corner.webp.b64 assets_14-sushi-bento.webp.b64 assets_15-hotpot-night.webp.b64 assets_16-cat-sneak.webp.b64 assets_17-rainy-window.webp.b64 assets_18-camping.webp.b64 assets_19-space-fridge.webp.b64 assets_thumb-13-coffee-corner.webp.b64 assets_thumb-14-sushi-bento.webp.b64 assets_thumb-15-hotpot-night.webp.b64 assets_thumb-16-cat-sneak.webp.b64 assets_thumb-17-rainy-window.webp.b64 assets_thumb-18-camping.webp.b64 assets_thumb-19-space-fridge.webp.b64"
for f in $FILES; do
  fetch "$f" "$STAGE/$f" || { echo "FETCH_FAILED $f"; exit 1; }
done
cat "$STAGE/index.html.b64" | base64 -d > "$STAGE/index.html" || { echo DECODE_INDEX_FAILED; exit 1; }
for f in $FILES; do
  case "$f" in
    index.html.b64) continue;;
    assets_*) rel=$(echo "$f" | sed 's/^assets_/assets\//; s/\.b64$//'); base64 -d "$STAGE/$f" > "$STAGE/$rel" || { echo "DECODE_FAILED $f"; exit 1; };;
  esac
done
for p in 00 01 02; do fetch "zip19.part$p" "$STAGE/zip19.part$p" || { echo "FETCH_ZIPPART_FAILED $p"; exit 1; }; done
cat "$STAGE/zip19.part00" "$STAGE/zip19.part01" "$STAGE/zip19.part02" | base64 -d > "$STAGE/assets/MrFresh-Wallpapers-19.zip" || { echo DECODE_ZIP_FAILED; exit 1; }
cd "$STAGE" && sha256sum -c manifest19.sha256 > /tmp/wp19-precheck.txt 2>&1 || { echo PRECHECK_FAILED; cat /tmp/wp19-precheck.txt; exit 1; }
echo "PRECHECK_OK=$(grep -c ': OK' /tmp/wp19-precheck.txt)"
cp -a "$SITE/index.html" "/root/wallpapers-index.bak-20261229" 2>/dev/null || true
install -m 644 "$STAGE/index.html" "$SITE/index.html"
for f in assets/*.webp assets/MrFresh-Wallpapers-19.zip; do install -m 644 "$STAGE/$f" "$SITE/$f"; done
rm -f "$SITE/assets/MrFresh-Wallpapers-12.zip"
cd "$SITE" && sha256sum -c "$STAGE/manifest19.sha256" > /tmp/wp19-postcheck.txt 2>&1 || { echo POSTCHECK_FAILED; cat /tmp/wp19-postcheck.txt; exit 1; }
echo "POSTCHECK_OK=$(grep -c ': OK' /tmp/wp19-postcheck.txt)"
[ -f "$SITE/assets/MrFresh-Wallpapers-12.zip" ] && echo "OLD_ZIP_PRESENT=1" || echo "OLD_ZIP_PRESENT=0"
echo "PAGE_HTTP=$(curl -s -o /dev/null -w '%{http_code}' -m 15 https://jiangruansoft.com/wallpapers/)"
echo "ZIP19_HTTP=$(curl -s -o /dev/null -w '%{http_code}' -m 15 https://jiangruansoft.com/wallpapers/assets/MrFresh-Wallpapers-19.zip)"
echo "ZIP12_HTTP=$(curl -s -o /dev/null -w '%{http_code}' -m 15 https://jiangruansoft.com/wallpapers/assets/MrFresh-Wallpapers-12.zip)"
echo DEPLOY19_DONE
