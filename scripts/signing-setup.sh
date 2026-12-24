#!/bin/bash
# Run once per Mac. Makes a self-signed certificate in a keychain of its own,
# outside the repository. Leaves trust settings and your other keychains alone.
set -euo pipefail
DIR="$HOME/Library/Application Support/FXer Signing"
KEYCHAIN="$DIR/fxer.keychain-db"
if [[ -e "$DIR" ]]; then echo "already set up in $DIR"; exit; fi

umask 077
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DIR"
openssl rand -hex 24 > "$DIR/password"
PASSWORD="$(cat "$DIR/password")"

cat > "$TMP/cert.cnf" <<'CONF'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=FXer Local Signing
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "FXer Local Signing" \
  -passout "file:$DIR/password" -out "$TMP/identity.p12"

security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"
security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null
echo "ready: scripts/build.sh now signs with it"
