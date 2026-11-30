#!/usr/bin/env bash
# 每日备份：pg_dump 全库 + 逻辑备份（JSON 快照 + 订单账本 JSONL + SHA-256 清单）
# OSS 第二存储：建桶后把 OSS_SYNC=1 并配置 ossutil（桶须北京地域、私有、开启版本控制）
set -euo pipefail
cd /opt/jiangruan-account
set -a; . ./.env; set +a
STAMP=$(date +%F)
mkdir -p backups
pg_dump "$DATABASE_URL" --format=custom --file="backups/pgdump-${STAMP}.dump"
node dist/scripts/backup.js
sha256sum "backups/pgdump-${STAMP}.dump" >> backups/SHA256SUMS
# 本地保留 14 天
find backups -name 'pgdump-*.dump' -mtime +14 -delete
if [ "${OSS_SYNC:-0}" = "1" ]; then
  ossutil -c /opt/jiangruan-account/.ossutilconfig cp -r backups/ "${OSS_BUCKET_URL}/jiangruan-account-backups/" --update
  echo "oss sync done"
else
  echo "OSS_SYNC not enabled, local backup only"
fi
echo "backup stage done ${STAMP}"
