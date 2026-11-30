#!/bin/bash
# jiangruan-account stage5: add /account/ location to jiangruansoft.com server block, test, reload, public self-test
set -e
F=/etc/nginx/sites-available/default
if grep -q "location /account/" "$F"; then
  echo "already present, skip insert"
else
  BK="$F.bak-jr-$(date +%Y%m%d%H%M%S)"
  cp "$F" "$BK"; echo "backup: $BK"
  python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
snippet = """
    # Jiangruan account service (local 8388)
    location /account/ {
        proxy_pass http://127.0.0.1:8388/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        client_max_body_size 64k;
    }
"""
anchor = 'server_name www.jiangruansoft.com jiangruansoft.com;'
i = s.index(anchor)
j = s.index('\n    location / {', i)
s = s[:j] + snippet + s[j:]
open(p, 'w').write(s)
print('inserted /account/ location')
PY
  if ! nginx -t; then
    echo "nginx -t failed, restoring backup"
    cp "$BK" "$F"; nginx -t
    echo "STAGE5 ABORT: insert rolled back"
    exit 1
  fi
fi
nginx -t
systemctl reload nginx
sleep 1
echo "== public health =="; curl -fsS https://jiangruansoft.com/account/v1/health; echo
echo "== captcha =="; curl -fsS https://jiangruansoft.com/account/v1/auth/captcha | head -c 120; echo
echo "== site http code =="; curl -s -o /dev/null -w "%{http_code}\n" https://jiangruansoft.com/
echo "== verify health unchanged =="; curl -fsS https://jiangruansoft.com/health; echo
echo "STAGE5 DONE"
