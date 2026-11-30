#!/usr/bin/env bash
# Called by certbot after each new or renewed certificate: converts it into the PKCS#12 keystore
# used by WildFly's HTTPS listener (deploy/wildfly/https.cli, https-prod.properties).
# WildFly is stopped and started again by certbot's pre and post hooks (see configure.sh).
set -euo pipefail
. /etc/basilcare/basilcare.conf
live=${RENEWED_LINEAGE:-/etc/letsencrypt/live/basilcare}
out=/etc/basilcare/tls/web.p12
openssl pkcs12 -export -name web -in "$live/fullchain.pem" -inkey "$live/privkey.pem" \
    -out "$out.new" -passout "pass:$KEYSTORE_PASSWORD"
chown root:wildfly "$out.new"
chmod 640 "$out.new"
mv "$out.new" "$out"
