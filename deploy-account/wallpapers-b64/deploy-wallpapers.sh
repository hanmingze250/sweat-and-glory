#!/usr/bin/env bash
# Deploy 冰小鲜 wallpapers page to /var/www/html/wallpapers (2026-12-28)
# Usage: deploy-wallpapers.sh <files_commit>
set -u
COMMIT="$1"
DEST=/var/www/html/wallpapers
SRC="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@$COMMIT/deploy-account/wallpapers-b64"
ALT="https://raw.githubusercontent.com/hanmingze250/sweat-and-glory/$COMMIT/deploy-account/wallpapers-b64"
TMP=$(mktemp -d)
mkdir -p "$DEST/assets" "$TMP/assets"
curl -fsSL "$SRC/manifest.sha256" -o "$TMP/manifest.sha256" 2>/dev/null || curl -fsSL "$ALT/manifest.sha256" -o "$TMP/manifest.sha256"
while read -r hash path; do
  curl -fsSL "$SRC/$path.b64" -o "$TMP/$path.b64" 2>/dev/null || curl -fsSL "$ALT/$path.b64" -o "$TMP/$path.b64"
  base64 -d "$TMP/$path.b64" > "$DEST/$path" 2>/dev/null
  got=$(sha256sum "$DEST/$path" | cut -d' ' -f1)
  if [ "$got" != "$hash" ]; then
    curl -fsSL "$ALT/$path.b64" -o "$TMP/$path.b64" && base64 -d "$TMP/$path.b64" > "$DEST/$path"
  fi
done < "$TMP/manifest.sha256"
cp "$TMP/manifest.sha256" "$DEST/manifest.sha256"
cd "$DEST"
sha256sum -c manifest.sha256 > /tmp/wallpapers-verify.txt 2>&1
echo "VERIFY_OK_COUNT: $(grep -c ': OK' /tmp/wallpapers-verify.txt)"
echo "VERIFY_FAIL_COUNT: $(grep -c 'FAILED' /tmp/wallpapers-verify.txt)"
rm -f "$DEST/manifest.sha256"
rm -rf "$TMP"
echo "WALLPAPERS_DEPLOY_DONE"
