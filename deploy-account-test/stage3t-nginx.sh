#!/bin/bash
# jiangruan-account-test stage3t: add /account-test/ location right after the
# server_name line of the jiangruansoft.com block (same method as prod stage5).
# Backup first; nginx -t failure restores the backup automatically.
# Existing segments (site, /verify, /health, /account/) are not modified.
set -e
F=/etc/nginx/sites-available/default
grep -n "location" "$F" | head -20
if grep -q "location /account-test/" "$F"; then
  echo "already present, skip insert"
else
  BK="$F.bak-jrtest-$(date +%Y%m%d%H%M%S)"
  cp "$F" "$BK"; echo "backup: $BK"
  python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
snippet = "\n\t# Jiangruan account TEST instance (local 8399)\n\tlocation /account-test/ {\n\t\tproxy_pass http://127.0.0.1:8399/;\n\t\tproxy_set_header Host $host;\n\t\tproxy_set_header X-Real-IP $remote_addr;\n\t\tproxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;\n\t\tproxy_set_header X-Forwarded-Proto $scheme;\n\t\tclient_max_body_size 64k;\n\t}\n"
anchor = 'server_name www.jiangruansoft.com jiangruansoft.com;'
i = s.index(anchor)
j = s.index('\n', i) + 1
s = s[:j] + snippet + s[j:]
open(p, 'w').write(s)
print('inserted /account-test/ location after server_name line')
PY
  if ! nginx -t; then
    echo "nginx -t failed, restoring backup"
    cp "$BK" "$F"; nginx -t
    echo "STAGE3T ABORT: insert rolled back"
    exit 1
  fi
fi
nginx -t
systemctl reload nginx
sleep 1
echo "== public test health =="; curl -fsS https://jiangruansoft.com/account-test/v1/health; echo
echo "== public test captcha http code (expect 200) =="; curl -s -o /dev/null -w "%{http_code}\n" https://jiangruansoft.com/account-test/v1/captcha
echo "== production regression: /account/ health =="; curl -fsS https://jiangruansoft.com/account/v1/health; echo
echo "== site http code =="; curl -s -o /dev/null -w "%{http_code}\n" https://jiangruansoft.com/
echo "== verify health unchanged =="; curl -fsS https://jiangruansoft.com/health; echo
echo "STAGE3T DONE"
