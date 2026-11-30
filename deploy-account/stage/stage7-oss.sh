#!/bin/bash
# jiangruan-account stage7: install ossutil, update backup.sh, enable OSS sync, test backup + verify objects
set -e
BUCKET="${1:?bucket name required}"
cd /opt/jiangruan-account
curl -fsSL "https://cdn.jsdelivr.net/gh/hanmingze250/sweat-and-glory@386df0a3df28dd3d846175acd7a0680a5842290a/deploy-account/deploy/backup.sh" -o deploy/backup.sh.tmp
echo "c597038e984c72abbad5293311d13b11b0bc321cb84ea136067545e1a3145569  deploy/backup.sh.tmp" | sha256sum -c -
mv deploy/backup.sh.tmp deploy/backup.sh
chmod +x deploy/backup.sh; chown jiangruan:jiangruan deploy/backup.sh
if ! command -v ossutil >/dev/null 2>&1; then
  curl -fsSL "https://gosspublic.alicdn.com/ossutil/1.7.19/ossutil64" -o /usr/local/bin/ossutil
  chmod +x /usr/local/bin/ossutil
fi
ossutil --version
grep -q '^OSS_SYNC=' .env || echo 'OSS_SYNC=1' >> .env
grep -q '^OSS_BUCKET_URL=' .env || echo "OSS_BUCKET_URL=oss://${BUCKET}" >> .env
chown jiangruan:jiangruan .env; chmod 600 .env
su jiangruan -s /bin/bash -c "/opt/jiangruan-account/deploy/backup.sh"
echo "== oss objects =="
su jiangruan -s /bin/bash -c "ossutil -c /opt/jiangruan-account/.ossutilconfig ls oss://${BUCKET}/jiangruan-account-backups/ | head -20"
echo "STAGE7 DONE"
