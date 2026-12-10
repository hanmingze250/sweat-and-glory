#!/bin/bash
# jiangruan-account-test stage4t: smoke test + isolation check + handout of the
# TEST entitlement public key (public key only; safe to print for the client side).
# Read-only except for the HTTP probes. Any failed expectation aborts non-zero.
set -e
fail() { echo "STAGE4T FAIL: $1"; exit 1; }
echo "== services active =="
systemctl is-active jiangruan-account-test | grep -q '^active$' || fail "jiangruan-account-test not active"
systemctl is-active jiangruan-account | grep -q '^active$' || fail "production jiangruan-account not active"
echo "== local test instance =="
curl -fsS http://127.0.0.1:8399/v1/health; echo
CODE=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8399/v1/captcha)
[ "$CODE" = "200" ] || fail "local /v1/captcha http $CODE"
echo "local captcha 200 ok"
echo "== public test instance =="
curl -fsS https://jiangruansoft.com/account-test/v1/health; echo
CODE=$(curl -s -o /dev/null -w "%{http_code}" https://jiangruansoft.com/account-test/v1/captcha)
[ "$CODE" = "200" ] || fail "public /account-test/v1/captcha http $CODE"
echo "public captcha 200 ok"
CODE=$(curl -s -o /dev/null -w "%{http_code}" https://jiangruansoft.com/account-test/v1/me)
[ "$CODE" = "401" ] || fail "public /account-test/v1/me expected 401, got $CODE"
echo "unauthenticated /v1/me 401 ok"
echo "== isolation: test db must not be the production db =="
TDB=$(su postgres -c "psql -tAc \"SELECT count(*) FROM pg_database WHERE datname IN ('jiangruan_account','jiangruan_account_test')\"")
[ "$TDB" = "2" ] || fail "expected both databases to exist"
USERS_TEST=$(PGPASSWORD="$(cat /opt/jiangruan-account-test/.dbpass)" psql -h 127.0.0.1 -U jiangruan_account_test -d jiangruan_account_test -tAc "SELECT count(*) FROM users")
echo "test db users count: $USERS_TEST (test data only; production db is separate)"
echo "== production regression =="
curl -fsS https://jiangruansoft.com/account/v1/health; echo
CODE=$(curl -s -o /dev/null -w "%{http_code}" https://jiangruansoft.com/)
[ "$CODE" = "200" ] || fail "site root http $CODE"
curl -fsS https://jiangruansoft.com/health; echo
echo "== TEST entitlement public key (give this to the client side for the test build) =="
echo "== TEST_ENTITLEMENT_PUBLIC_KEY_BEGIN =="
cat /opt/jiangruan-account-test/secrets/entitlement_public.pem
echo "== TEST_ENTITLEMENT_PUBLIC_KEY_END =="
echo "mock联调: BASE_URL=https://jiangruansoft.com/account-test MOCK_PAY_SECRET=<redacted> npx tsx scripts/mock-pay.ts <orderNo>"
echo "STAGE4T DONE"
