#!/usr/bin/env bash
# Self-signed HTTPS certificate for a laptop or the CI (the server uses Let's Encrypt: deploy/linux).
#   TLS_KEYSTORE_PASSWORD=... dev-cert.sh <keystore.p12> <domain>
#
# Writes, next to the keystore:
#   <keystore name>.crt   the certificate: trust it in the browser/OS (start.sh offers to) and in Node-RED
#   truststore.p12        the JDK's authorities plus this certificate, for WildFly's own HTTPS calls
#                         (the API reads the IAM's public keys at https://iam.<domain>/jwk)
#
# The certificate names farmer., admin., api. and iam.<domain>, plus localhost. It is created once and
# kept, so browsers only have to trust it once; it is replaced when the domain or TLS_KEYSTORE_PASSWORD
# changes. A keystore without the .generated-for marker was supplied by an operator: never replaced.
set -euo pipefail

KEYSTORE=${1:?usage: dev-cert.sh <keystore.p12> <domain>}
DOMAIN=${2:?usage: dev-cert.sh <keystore.p12> <domain>}
: "${TLS_KEYSTORE_PASSWORD:?TLS_KEYSTORE_PASSWORD must be set}"
DIR=$(dirname "$KEYSTORE")
CRT=${KEYSTORE%.p12}.crt
TRUSTSTORE=$DIR/truststore.p12
MARKER=$DIR/.generated-for
WANTED="hosts $DOMAIN"   # changing this text makes existing laptops generate a new certificate
mkdir -p "$DIR"

regenerate=0
if [ ! -f "$KEYSTORE" ]; then
    regenerate=1
elif ! keytool -list -keystore "$KEYSTORE" -storepass "$TLS_KEYSTORE_PASSWORD" >/dev/null 2>&1; then
    if [ ! -f "$MARKER" ]; then
        echo "TLS keystore $KEYSTORE does not open with TLS_KEYSTORE_PASSWORD" >&2
        exit 1
    fi
    echo "TLS_KEYSTORE_PASSWORD changed: replacing the self-signed certificate (trust the new one again)"
    regenerate=1
elif [ -f "$MARKER" ] && [ "$(cat "$MARKER")" != "$WANTED" ]; then
    regenerate=1
fi

if [ "$regenerate" = 1 ]; then
    echo "Generating a self-signed TLS certificate for farmer/admin/api/iam.$DOMAIN"
    rm -f "$KEYSTORE" "$CRT" "$TRUSTSTORE"
    keytool -genkeypair -noprompt -alias basilcare -keyalg RSA -keysize 2048 -validity 397 \
        -storetype PKCS12 -keystore "$KEYSTORE" -storepass "$TLS_KEYSTORE_PASSWORD" \
        -dname "CN=farmer.$DOMAIN, O=BasilCare" -ext "EKU=serverAuth" \
        -ext "SAN=dns:farmer.$DOMAIN,dns:admin.$DOMAIN,dns:api.$DOMAIN,dns:iam.$DOMAIN,dns:localhost,ip:127.0.0.1"
    keytool -exportcert -rfc -alias basilcare -keystore "$KEYSTORE" \
        -storepass "$TLS_KEYSTORE_PASSWORD" -file "$CRT"
    echo "$WANTED" > "$MARKER"
fi

if [ ! -f "$TRUSTSTORE" ]; then
    java_home=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v keytool)")")")}
    keytool -importkeystore -noprompt -srckeystore "$java_home/lib/security/cacerts" -srcstorepass changeit \
        -destkeystore "$TRUSTSTORE" -deststoretype PKCS12 -deststorepass changeit >/dev/null 2>&1
    if [ -f "$CRT" ]; then
        keytool -importcert -noprompt -alias basilcare-dev -file "$CRT" \
            -keystore "$TRUSTSTORE" -storepass changeit >/dev/null
    fi
fi
echo "Certificate: $CRT"
