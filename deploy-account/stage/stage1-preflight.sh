#!/bin/bash
# jiangruan-account stage1: preflight, read-only
echo "== whoami =="; id
echo "== os =="; grep PRETTY /etc/os-release
echo "== node/npm =="; node -v 2>&1; npm -v 2>&1; which node
echo "== psql =="; psql --version 2>&1; ls /usr/lib/postgresql/ 2>&1
echo "== nginx =="; nginx -v 2>&1; systemctl is-active nginx 2>&1
echo "== ports =="; ss -ltn | grep -E ':(80|443|5432|8377|8388) ' || true
echo "== disk/mem =="; df -h / | tail -1; free -m | head -2
echo "== www =="; ls /var/www/html/ 2>&1 | head
echo "== nginx server file for jiangruansoft.com =="; grep -rl "jiangruansoft.com" /etc/nginx/ 2>/dev/null
echo "== existing services =="; systemctl list-units --type=service --state=running | grep -E "damei|verify|postgres|node" || true
echo "STAGE1 DONE"
