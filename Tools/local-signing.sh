#!/bin/bash
# One-time setup for local development. No changes to trust settings or TCC.
set -euo pipefail
umask 077
name="InPlaceTranslate Local Signing (local.zero.InPlaceTranslate)"
login="$HOME/Library/Keychains/login.keychain-db"
[[ -f "$login" ]] || { echo "找不到当前用户的登录钥匙串。" >&2; exit 1; }
if /usr/bin/security find-certificate -c "$name" "$login" >/dev/null 2>&1; then
    echo "已有译镜签名证书，保留现有身份。"
    exit 0
fi
tmp="$(mktemp -d "${TMPDIR:-/tmp}/InPlaceSigning.XXXXXXXX")"
trap 'rm -f "$tmp/signing.cnf" "$tmp/key.pem" "$tmp/cert.pem" "$tmp/pair.pem"; rmdir "$tmp"' EXIT
cat > "$tmp/signing.cnf" <<CONFIG
[req]
prompt = no
distinguished_name = dn
x509_extensions = signing
[dn]
CN = $name
[signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CONFIG
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 3650 \
    -config "$tmp/signing.cnf" -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
cat "$tmp/cert.pem" "$tmp/key.pem" > "$tmp/pair.pem"
# Import the new signing pair only. Permit codesign to use the non-extractable key.
/usr/bin/security import "$tmp/pair.pem" -f pemseq -k "$login" -x -T /usr/bin/codesign
