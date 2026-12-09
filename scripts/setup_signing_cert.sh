#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="NotchIsland Dev Cert"
KEYCHAIN_PATH="$HOME/Library/Keychains/login.keychain-db"

echo "Checking existing code signing identities..."
if security find-identity -v -p codesigning | grep -q "$CERT_NAME"; then
    echo "OK: Persistent signing certificate '$CERT_NAME' is already installed and trusted."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

OPENSSL_CNF="$TMP_DIR/codesign.cnf"
KEY_PEM="$TMP_DIR/key.pem"
CERT_PEM="$TMP_DIR/cert.pem"
P12_FILE="$TMP_DIR/cert.p12"

cat > "$OPENSSL_CNF" <<'EOF'
[ req ]
distinguished_name = req_distinguished_name
x509_extensions    = v3_codesign
prompt             = no

[ req_distinguished_name ]
CN = NotchIsland Dev Cert
O  = NotchIsland Personal

[ v3_codesign ]
basicConstraints       = critical, CA:false
keyUsage               = critical, digitalSignature
extendedKeyUsage       = critical, codeSigning
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid:always,issuer
EOF

P12_PASS="notchisland-local"

echo "Generating 2048-bit RSA self-signed Code Signing certificate..."
openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$KEY_PEM" \
    -out "$CERT_PEM" \
    -days 3650 \
    -config "$OPENSSL_CNF" >/dev/null 2>&1

openssl pkcs12 -export \
    -out "$P12_FILE" \
    -inkey "$KEY_PEM" \
    -in "$CERT_PEM" \
    -certpbe PBE-SHA1-3DES \
    -keypbe PBE-SHA1-3DES \
    -macalg sha1 \
    -passout "pass:$P12_PASS" >/dev/null 2>&1

echo "Importing identity into login keychain ($KEYCHAIN_PATH)..."
security import "$P12_FILE" \
    -k "$KEYCHAIN_PATH" \
    -P "$P12_PASS" \
    -T /usr/bin/codesign \
    -T /usr/bin/security

echo "Setting trust for Code Signing (macOS may prompt for your login password once)..."
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN_PATH" "$CERT_PEM"

echo ""
echo "Installed identities:"
security find-identity -v -p codesigning
