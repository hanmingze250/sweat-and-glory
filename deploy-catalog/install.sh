#!/usr/bin/env bash
# 冰小鲜食材目录 · 服务器安装脚本（经 jsDelivr 中转拉取，SHA-256 校验后落地）
# 用法：bash install.sh <commit-sha>
set -u
SHA="${1:-}"
if [ -z "$SHA" ]; then echo "ABORT: missing commit sha"; exit 1; fi
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@${SHA}/deploy-catalog"
TMP="$(mktemp -d)"
echo "== pull catalog files from jsDelivr @ ${SHA} =="
curl -fsSL "$BASE/catalog.json" -o "$TMP/catalog.json" || { echo "ABORT: pull catalog.json failed"; exit 1; }
curl -fsSL "$BASE/version.json" -o "$TMP/version.json" || { echo "ABORT: pull version.json failed"; exit 1; }
EXPECT="$(sed -n 's/.*"sha256": *"\([0-9a-f]*\)".*/\1/p' "$TMP/version.json")"
ACTUAL="$(sha256sum "$TMP/catalog.json" | awk '{print $1}')"
echo "sha256 expect=$EXPECT"
echo "sha256 actual=$ACTUAL"
if [ "$EXPECT" != "$ACTUAL" ]; then echo "ABORT: sha256 mismatch, nothing installed"; exit 1; fi
ROOT="$(nginx -T 2>/dev/null | awk '/server_name[[:space:]]+jiangruansoft\.com/{f=1} f&&/^[[:space:]]*root[[:space:]]/{gsub(/;/,"",$2); print $2; exit}')"
if [ -z "$ROOT" ]; then ROOT="/var/www/html"; fi
echo "web root = $ROOT"
DEST="$ROOT/catalog/v1"
mkdir -p "$DEST" || { echo "ABORT: cannot mkdir $DEST (need sudo?)"; exit 1; }
cp "$TMP/catalog.json" "$DEST/catalog.json" && cp "$TMP/version.json" "$DEST/version.json" || { echo "ABORT: copy failed"; exit 1; }
INSTALLED="$(sha256sum "$DEST/catalog.json" | awk '{print $1}')"
if [ "$INSTALLED" != "$EXPECT" ]; then echo "ABORT: installed file hash mismatch"; exit 1; fi
echo "CATALOG-INSTALL-DONE dest=$DEST sha256=$INSTALLED"
