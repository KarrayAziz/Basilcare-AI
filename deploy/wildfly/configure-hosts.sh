#!/usr/bin/env bash
# Applies the course's WildFly host scripts to a RUNNING WildFly, in the order they need:
#   reset-hosts.cli, https.cli, default-host.cli (Farmer app), add-host.cli (Admin app),
#   add-api.cli (api-1.0.war), add-api.cli (iam-1.0.war), reload.
# The same script is used by the laptop container (start.sh), the server (deploy/linux/deploy.sh)
# and the hosting CI, so the hosting configuration always comes from Git. Safe to run again.
#
#   configure-hosts.sh dev                    # properties/*-dev.properties.example (basilcare.test)
#   configure-hosts.sh prod your.domain.org   # properties/*-prod.properties.example, your-domain.tld replaced
#
# Environment: JBOSS_HOME (required), CONTROLLER (management address, default localhost:9990),
# PROPERTIES_DIR (where the resolved .properties are written, default
# $JBOSS_HOME/standalone/configuration/basilcare-hosts).
set -euo pipefail

ENVIRONMENT=${1:-}
DOMAIN=${2:-}
case "$ENVIRONMENT" in
    dev) ;;
    prod) [ -n "$DOMAIN" ] || { echo "usage: configure-hosts.sh prod <domain>" >&2; exit 2; } ;;
    *) echo "usage: configure-hosts.sh dev | prod <domain>" >&2; exit 2 ;;
esac
: "${JBOSS_HOME:?JBOSS_HOME must point to the WildFly installation}"

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${PROPERTIES_DIR:-$JBOSS_HOME/standalone/configuration/basilcare-hosts}
CLI=("$JBOSS_HOME/bin/jboss-cli.sh" --connect "--controller=${CONTROLLER:-localhost:9990}" --timeout=120000)

running() { "${CLI[@]}" --command=":read-attribute(name=server-state)" 2>/dev/null | grep -q running; }
wait_running() {
    for _ in $(seq 1 60); do running && return 0; sleep 3; done
    echo "WildFly does not answer on its management interface" >&2
    return 1
}

echo "== WildFly hosts ($ENVIRONMENT${DOMAIN:+, $DOMAIN})"
wait_running

# The course scripts take their values from .properties files; ours are written from the .example
# files (real ones may hold server paths, so they are not committed).
mkdir -p "$OUT"
chmod 700 "$OUT"
for example in "$HERE"/properties/*-"$ENVIRONMENT".properties.example; do
    if [ -n "$DOMAIN" ]; then
        sed -e "s/your-domain\.tld/$DOMAIN/g" "$example" > "$OUT/$(basename "$example" .example)"
    else
        cp "$example" "$OUT/$(basename "$example" .example)"
    fi
done

# Keep the untouched server configuration once, to compare or to start again by hand.
config=$JBOSS_HOME/standalone/configuration
[ -f "$config/standalone.xml.before-hosts" ] || cp -p "$config/standalone.xml" "$config/standalone.xml.before-hosts"

run_cli() {   # run_cli <script> [<properties name>]
    echo ">>> $1 ${2:-}"
    if [ -n "${2:-}" ]; then
        "${CLI[@]}" --file="$HERE/$1" --properties="$OUT/$2-$ENVIRONMENT.properties"
    else
        "${CLI[@]}" --file="$HERE/$1"
    fi
}
run_cli reset-hosts.cli > /dev/null
run_cli https.cli https
run_cli default-host.cli default-host
run_cli add-host.cli admin-host
run_cli add-api.cli api
run_cli add-api.cli iam
"${CLI[@]}" --command=reload
wait_running
echo "== WildFly hosts configured"
