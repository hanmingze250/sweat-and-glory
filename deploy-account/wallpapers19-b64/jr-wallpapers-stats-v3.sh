#!/usr/bin/env bash
# jr-wallpapers-stats.sh — daily /wallpapers/ traffic summary from nginx access.log
# Usage: jr-wallpapers-stats.sh [YYYY-MM-DD]   (default: yesterday)
# Appends one block to /var/log/wallpapers-stats/summary.log, refreshes latest.txt.
# PRINT_ONLY=1 prints the block without appending (for same-day partial reads).
set -u
ISO="${1:-$(date -d yesterday +%F)}"
LOGD=$(date -d "$ISO" +%d/%b/%Y)
OUTDIR=/var/log/wallpapers-stats
mkdir -p "$OUTDIR"
SUMMARY="$OUTDIR/summary.log"
if [ "${PRINT_ONLY:-0}" != "1" ] && grep -q "^=== $ISO ===" "$SUMMARY" 2>/dev/null; then
  mkdir -p /var/www/html/stats-feed && cp "$SUMMARY" /var/www/html/stats-feed/d0d60d24ef6ce1c5686dbb15d5455199.txt && chmod 644 /var/www/html/stats-feed/d0d60d24ef6ce1c5686dbb15d5455199.txt
  echo "ALREADY_HAVE $ISO"
  exit 0
fi
TMP=$(mktemp)
{ [ -f /var/log/nginx/access.log ] && cat /var/log/nginx/access.log
  [ -f /var/log/nginx/access.log.1 ] && cat /var/log/nginx/access.log.1
  [ -f /var/log/nginx/access.log.1.gz ] && zcat /var/log/nginx/access.log.1.gz
} 2>/dev/null | grep "\[$LOGD" | grep '/wallpapers/' > "$TMP" || true
PV=$(grep -cE '"GET /wallpapers/(index\.html)? HTTP[^"]*" 200 ' "$TMP" || true)
ZIP=$(grep -cE '"GET /wallpapers/assets/MrFresh-Wallpapers-19\.zip HTTP[^"]*" 200 ' "$TMP" || true)
UV=$(awk '{print $1}' "$TMP" | sort -u | wc -l)
IMGS=""
for f in 01-main-character.webp 02-fridge-magnets.webp 03-breakfast-morning.webp 04-minimal-pink.webp 05-winter-scarf.webp 06-pink-duo.webp 07-goodnight.webp 08-market-shopping.webp 09-french-door.webp 10-retro-single-door.webp 11-mini-desktop.webp 12-fridge-family.webp 13-coffee-corner.webp 14-sushi-bento.webp 15-hotpot-night.webp 16-cat-sneak.webp 17-rainy-window.webp 18-camping.webp 19-space-fridge.webp; do
  C=$(grep -cE "\"GET /wallpapers/assets/$f HTTP[^\"]*\" 200 " "$TMP" || true)
  IMGS="${IMGS}img_$f=$C
"
done
REFS=$(awk -F'"' '{ r=$4; if (r=="-" || r=="") { h="-" } else { h=r; sub(/^https?:\/\//,"",h); sub(/\/.*$/,"",h) } c[h]++ } END { for (k in c) print c[k], k }' "$TMP" | sort -rn)
PIN=$(echo "$REFS" | awk 'tolower($2) ~ /pinterest/ { s+=$1 } END { print s+0 }')
DIRECT=$(echo "$REFS" | awk '$2=="-" { print $1 }')
TOP=$(echo "$REFS" | head -5 | awk '{ printf "%s=%s,", $2, $1 }' | sed 's/,$//')
BLOCK="=== $ISO ===
pv=$PV
uv=$UV
zip=$ZIP
${IMGS}ref_pinterest=$PIN
ref_direct=${DIRECT:-0}
ref_top=$TOP"
if [ "${PRINT_ONLY:-0}" = "1" ]; then
  echo "$BLOCK"
else
  echo "$BLOCK" >> "$SUMMARY"
  echo "$BLOCK" > "$OUTDIR/latest.txt"
  mkdir -p /var/www/html/stats-feed && cp "$SUMMARY" /var/www/html/stats-feed/d0d60d24ef6ce1c5686dbb15d5455199.txt && chmod 644 /var/www/html/stats-feed/d0d60d24ef6ce1c5686dbb15d5455199.txt
  echo "APPENDED $ISO"
fi
rm -f "$TMP"
