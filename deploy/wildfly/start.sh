#!/usr/bin/env bash
# Entry point of the laptop WildFly container (deploy/compose.yaml). It reproduces the server:
#   1. WildFly listens on the standard ports 80 and 443: the course scripts redirect port 80 to HTTPS
#      and send HSTS on port 443, matching on the port number;
#   2. once it runs, configure-hosts.sh applies the course's host scripts with the dev properties.
# The certificate and the JVM truststore come from the certs service (dev-cert.sh), which runs first.
set -euo pipefail

HOSTING_DIR=$(cd "$(dirname "$0")" && pwd)
CERTS=$JBOSS_HOME/certs
if [ ! -f "$CERTS/basilcare.p12" ] || [ ! -f "$CERTS/truststore.p12" ]; then
    echo "Missing the certificate in $CERTS (made by the certs service of deploy/compose.yaml)" >&2
    exit 1
fi

# The truststore lets the API verify https://iam.basilcare.test/jwk (self-signed on a laptop).
export LAUNCH_JBOSS_IN_BACKGROUND=true   # standalone.sh passes stop signals on to the server
"$JBOSS_HOME/bin/standalone.sh" -b 0.0.0.0 -Djboss.http.port=80 -Djboss.https.port=443 \
    -Djavax.net.ssl.trustStore="$CERTS/truststore.p12" -Djavax.net.ssl.trustStorePassword=changeit "$@" &
server=$!
trap 'kill -TERM "$server" 2>/dev/null; wait "$server"' TERM INT

if ! bash "$HOSTING_DIR/configure-hosts.sh" dev; then
    echo "Host configuration failed: stopping WildFly" >&2
    kill -TERM "$server"
    wait "$server" || true
    exit 1
fi
wait "$server"
