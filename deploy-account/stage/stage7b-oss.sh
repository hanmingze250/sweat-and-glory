#!/bin/bash
# jiangruan-account stage7b: install ossutil v1 (zip route), enable OSS sync, test backup + verify objects
set -e
BUCKET="${1:?bucket name required}"
cd /opt/jiangruan-account
if ! command -v ossutil >/dev/null 2>&1; then
  curl -fsSL "https://gosspublic.alicdn.com/ossutil/1.7.19/ossutil-v1.7.19-linux-amd64.zip" -o /tmp/ossutil.zip
  rm -rf /tmp/ossutil-x; mkdir -p /tmp/ossutil-x
  python3 -m zipfile -e /tmp/ossutil.zip /tmp/ossutil-x
  BIN=$(find /tmp/ossutil-x -type f -name 'ossutil*' | head -1)
  test -n "$BIN"
  install -m 0755 "$BIN" /usr/local/bin/ossutil
fi
ossutil --version
grep -q '^OSS_SYNC=' .env || echo 'OSS_SYNC=1' >> .env
grep -q '^OSS_BUCKET_URL=' .env || echo "OSS_BUCKET_URL=oss://${BUCKET}" >> .env
chown jiangruan:jiangruan .env; chmod 600 .env
su jiangruan -s /bin/bash -c "/opt/jiangruan-account/deploy/backup.sh"
echo "== oss objects =="
su jiangruan -s /bin/bash -c "ossutil -c /opt/jiangruan-account/.ossutilconfig ls oss://${BUCKET}/jiangruan-account-backups/ | head -20"
echo "STAGE7B DONE"
