#!/usr/bin/env bash
# Wait until the laptop's WildFly serves the API and the IAM keys on their own hosts.
#   bash deploy/wait_ready.sh [domain, default basilcare.test] [attempts, 3 s apart, default 60]
# Connects to 127.0.0.1 whatever the hosts file says (--resolve). -k: readiness only; the
# certificate is checked by the smoke tests (--cafile).
set -euo pipefail
DOMAIN="${1:-basilcare.test}"
TRIES="${2:-60}"
ready() {   # ready <host> <path>
    curl -kfsS --resolve "$1.$DOMAIN:443:127.0.0.1" "https://$1.$DOMAIN$2" >/dev/null 2>&1
}
for _ in $(seq 1 "$TRIES"); do
    if ready api /api/health && ready iam /jwk && ready farmer / && ready admin /; then
        echo "WildFly ready: https://farmer.$DOMAIN"
        exit 0
    fi
    sleep 3
done
echo "WildFly did not become ready for $DOMAIN" >&2
exit 1
