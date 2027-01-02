#!/bin/bash
# sweat-glory android privacy pages deploy - staged
# stage 0: probe serving paths (read-only). stage 1: pull+verify+place (needs DOCROOT filled from stage 0).
BASE="https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@84d560020befa2cee1a645666d38b95d59e213ba/transit-privacy-sg"
RAW="https://raw.githubusercontent.com/hanmingze250/sweat-and-glory/84d560020befa2cee1a645666d38b95d59e213ba/transit-privacy-sg"
DOCROOT="/var/www/html"
stage="$1"
if [ "$stage" = "0" ]; then
  echo "== host =="; hostname; whoami; pwd
  echo "== find privacy-hm.html =="
  find /var/www /usr/share/nginx /srv /opt /home -maxdepth 6 -name "privacy-hm.html" 2>/dev/null
  echo "== nginx jiangruansoft blocks =="
  grep -rn "jiangruansoft" /etc/nginx/ 2>/dev/null | head -20
  echo "== nginx roots =="
  grep -rn "root " /etc/nginx/sites-enabled/ /etc/nginx/conf.d/ 2>/dev/null | head -20
  echo "STAGE0_DONE"
elif [ "$stage" = "1" ]; then
  echo "== docroot listing (before) =="; ls /var/www/html | head -30
  echo "== root lines in live config =="; grep -n "root" /etc/nginx/sites-available/default | head -10
  mkdir -p /tmp/sg-priv && cd /tmp/sg-priv || exit 1
  for f in index en ja zh-hant; do
    curl -fsSL "$BASE/$f.html" -o "$f.html" || curl -fsSL "$RAW/$f.html" -o "$f.html" || { echo "STAGE1_ABORT pull-$f"; exit 1; }
  done
  cat > expected.sha256 <<'EOF'
1bb0a635d9e9d35be50287a54a5932c96da43fb6d685be5b8f69ba955f067ace  index.html
0ecb629afdaecf2e2c14a695d8da2cf4582c5db0243b47ae4b3703070cf0ad5c  en.html
c9d3765c1da645dedbe5c7dfb9819e94fb2d1554f0cb3920452e7e4c87c2c0f2  ja.html
56549e970922e08650bdbdd972944e838be9851fa19b743b34faade20d918b20  zh-hant.html
EOF
  sha256sum -c expected.sha256 || { echo "STAGE1_ABORT hash-mismatch"; exit 1; }
  mkdir -p "$DOCROOT/privacy-sg" || { echo "STAGE1_ABORT mkdir"; exit 1; }
  cp index.html en.html ja.html zh-hant.html "$DOCROOT/privacy-sg/" || { echo "STAGE1_ABORT cp"; exit 1; }
  ls -l "$DOCROOT/privacy-sg/"
  (cd "$DOCROOT/privacy-sg" && sha256sum *.html)
  echo "STAGE1_DONE"
else
  echo "usage: deploy.sh 0|1"; exit 1
fi
