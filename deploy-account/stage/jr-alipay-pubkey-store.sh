#!/bin/bash
set -euo pipefail
SECRETS_DIR=/opt/jiangruan-account/secrets
TXT="$SECRETS_DIR/alipay-public-key.txt"
PEM="$SECRETS_DIR/alipay-public-key.pem"
if [ -e "$TXT" ]; then echo "ABORT: alipay public key file already exists"; exit 1; fi
printf '%s' 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEArX04bdsFhKBVu6DT9ehWe5vJG/xC+ij1k58Mm6QFFgjOYl0zokDKSE8jCx/j2qnfxJEqtEMRPZmopbt/KQf68Tu/2nSn/K1DMLZqMmhp6ryN2WZEmd7ZTp84B581HlnO6qErhHKzt8HRN6E2819b5MLZWc6aMQuuNXIf11zMCdV5XBoZpVBvl3LIAzbcpGyU/H7tfn26Yr7mkQFmLbUIhUzk7f/PolBsPafC+Q8Bt5n4yXHPpRudv922JuDpecLri05z67ON+Pj1+JyacWsyimXp4HBWKXcGdTDlcHrAwbzTdfB3XR7wufIKqeEORbXiHe9I6sNkBca99TozzDtSYwIDAQAB' > "$TXT"
{ echo "-----BEGIN PUBLIC KEY-----"; echo 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEArX04bdsFhKBVu6DT9ehWe5vJG/xC+ij1k58Mm6QFFgjOYl0zokDKSE8jCx/j2qnfxJEqtEMRPZmopbt/KQf68Tu/2nSn/K1DMLZqMmhp6ryN2WZEmd7ZTp84B581HlnO6qErhHKzt8HRN6E2819b5MLZWc6aMQuuNXIf11zMCdV5XBoZpVBvl3LIAzbcpGyU/H7tfn26Yr7mkQFmLbUIhUzk7f/PolBsPafC+Q8Bt5n4yXHPpRudv922JuDpecLri05z67ON+Pj1+JyacWsyimXp4HBWKXcGdTDlcHrAwbzTdfB3XR7wufIKqeEORbXiHe9I6sNkBca99TozzDtSYwIDAQAB' | fold -w 64; echo "-----END PUBLIC KEY-----"; } > "$PEM"
chown jiangruan:jiangruan "$TXT" "$PEM"
chmod 644 "$TXT" "$PEM"
echo "chars: $(tr -d '\n' < "$TXT" | wc -c)"
echo "sha256: $(tr -d '\n' < "$TXT" | sha256sum | cut -d' ' -f1)"
ls -la "$SECRETS_DIR"
echo "PUBKEY STORE DONE"
