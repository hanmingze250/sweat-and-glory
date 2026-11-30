#!/bin/bash
# jiangruan-account stage4: nginx probe, read-only (apply script is written after reading this output)
grep -rl "jiangruansoft.com" /etc/nginx/ 2>/dev/null | while read -r f; do echo "== FILE: $f =="; cat "$f"; done
echo "STAGE4 DONE"
