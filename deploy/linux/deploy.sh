#!/usr/bin/env bash
# Deploys a release on the server. Run by .github/workflows/deploy.yml through SSH, as root:
#   deploy.sh [--hosts] [--wildfly-version VERSION|latest] RELEASE_DIR
#
# RELEASE_DIR (assembled by deploy.yml) holds iam-1.0.war, api-1.0.war, frontends/{farmer,admin},
# node-red/{flows.json,settings.js}, assistant/ (the Python farmer assistant) and deploy/{wildfly,linux}.
#   1. WildFly: if VERSION is not the installed release, install it (install-wildfly.sh); an upgrade
#      starts from a clean standalone.xml, so the host scripts are applied again (step 4)
#   2. front-ends -> /var/opt/wildfly/www/{farmer,admin}
#   3. WARs -> deployments, each one waited for
#   4. --hosts, a new WildFly, or hosts not configured yet: the course's host scripts with the
#      production properties (deploy/wildfly/configure-hosts.sh prod $DOMAIN)
#   5. Node-RED flow and the assistant's code, 6. health of the four hosts over HTTPS, through their public names
set -euo pipefail

usage() { echo "usage: deploy.sh [--hosts] [--wildfly-version VERSION|latest] RELEASE_DIR" >&2; exit 2; }
HOSTS=false
WILDFLY_VERSION=""
while [ $# -gt 1 ]; do
    case "$1" in
        --hosts) HOSTS=true; shift ;;
        --wildfly-version) WILDFLY_VERSION=${2:?}; shift 2 ;;
        *) usage ;;
    esac
done
[ $# -eq 1 ] || usage
REL=$(cd "$1" && pwd)

JBOSS_HOME=/opt/wildfly
DEPLOYMENTS=$JBOSS_HOME/standalone/deployments
WWW=/var/opt/wildfly/www
NODE_RED_DIR=/var/lib/basilcare/node-red
ASSISTANT_DIR=/opt/basilcare/assistant
CLI=("$JBOSS_HOME/bin/jboss-cli.sh" --connect --timeout=120000)

[ "$(id -u)" -eq 0 ] || { echo "Run as root" >&2; exit 1; }
. /etc/basilcare/basilcare.conf
for f in iam-1.0.war api-1.0.war frontends/farmer/index.html frontends/admin/index.html \
         node-red/flows.json node-red/settings.js assistant/basilcare_assistant/http_server.py \
         deploy/wildfly/configure-hosts.sh deploy/linux/install-wildfly.sh; do
    [ -e "$REL/$f" ] || { echo "Release incomplete: missing $f" >&2; exit 1; }
done

installed_version() { basename "$(readlink -f "$JBOSS_HOME" 2>/dev/null)" | sed -n 's/^wildfly-//p'; }
running() { "${CLI[@]}" --command=":read-attribute(name=server-state)" 2>/dev/null | grep -q running; }
wait_running() {
    for _ in $(seq 1 60); do running && return 0; sleep 3; done
    echo "WildFly does not answer on its management interface, see: journalctl -u wildfly" >&2
    return 1
}

echo "== WildFly release"
if [ -n "$WILDFLY_VERSION" ]; then
    [ "$WILDFLY_VERSION" = latest ] && WILDFLY_VERSION=$(bash "$REL/deploy/wildfly/latest-version.sh")
    current=$(installed_version)
    if [ "$current" != "$WILDFLY_VERSION" ]; then
        echo "   ${current:-none} -> $WILDFLY_VERSION"
        systemctl stop wildfly 2>/dev/null || true
        bash "$REL/deploy/linux/install-wildfly.sh" "$WILDFLY_VERSION"
        HOSTS=true
    fi
fi
[ -f "$JBOSS_HOME/jboss-modules.jar" ] || { echo "WildFly is not installed: run install.sh or pass --wildfly-version latest" >&2; exit 1; }
echo "   WildFly $(installed_version)"

echo "== front-ends"
install -d -o wildfly -g wildfly "$WWW"
rsync -a --delete "$REL/frontends/farmer/" "$WWW/farmer/"
rsync -a --delete "$REL/frontends/admin/" "$WWW/admin/"
chown -R wildfly:wildfly "$WWW"

echo "== WARs"
stamp=$(mktemp)
staging=$(mktemp -d "$JBOSS_HOME/standalone/release.XXXXXX")
for war in iam-1.0.war api-1.0.war; do
    # copied next to deployments/ first, so the scanner only ever sees a complete file
    install -o wildfly -g wildfly -m 644 "$REL/$war" "$staging/$war"
    rm -f "$DEPLOYMENTS/$war.failed"
    mv "$staging/$war" "$DEPLOYMENTS/$war"
done
rmdir "$staging"
systemctl is-active --quiet wildfly || systemctl start wildfly
for war in iam-1.0.war api-1.0.war; do
    for _ in $(seq 1 90); do
        [ -f "$DEPLOYMENTS/$war.failed" ] && { echo "$war failed to deploy:" >&2; cat "$DEPLOYMENTS/$war.failed" >&2; exit 1; }
        [ "$DEPLOYMENTS/$war.deployed" -nt "$stamp" ] && break
        sleep 2
    done
    [ "$DEPLOYMENTS/$war.deployed" -nt "$stamp" ] || { echo "$war not deployed after 3 minutes" >&2; exit 1; }
    echo "   $war deployed"
done
rm -f "$stamp"

wait_running
if ! "${CLI[@]}" --command="/subsystem=undertow/server=default-server/host=api-host:read-resource" >/dev/null 2>&1; then
    HOSTS=true   # first deployment on this WildFly
fi
if $HOSTS; then
    JBOSS_HOME=$JBOSS_HOME PROPERTIES_DIR=/etc/basilcare/wildfly \
        bash "$REL/deploy/wildfly/configure-hosts.sh" prod "$DOMAIN"
fi

echo "== Node-RED"
if systemctl cat node-red.service >/dev/null 2>&1; then
    install -o nodered -g nodered -m 644 "$REL/node-red/flows.json" "$REL/node-red/settings.js" "$NODE_RED_DIR/"
    systemctl enable node-red >/dev/null 2>&1
    systemctl restart node-red
    echo "   flow installed, Node-RED restarted (headless)"
else
    echo "   node-red.service is not installed: skipped"
fi

echo "== farmer assistant"
if systemctl cat basilcare-assistant.service >/dev/null 2>&1; then
    install -d -m 755 "$ASSISTANT_DIR"
    rsync -a --delete --chmod=D755,F644 "$REL/assistant/" "$ASSISTANT_DIR/"
    systemctl enable basilcare-assistant >/dev/null 2>&1
    systemctl restart basilcare-assistant
    echo "   code installed, assistant restarted (127.0.0.1:8090)"
else
    echo "   basilcare-assistant.service is not installed: skipped"
fi

echo "== health (HTTPS through the public names)"
for url in "https://api.$DOMAIN/api/health" "https://iam.$DOMAIN/jwk" "https://farmer.$DOMAIN/" "https://admin.$DOMAIN/"; do
    ok=false
    for _ in $(seq 1 30); do
        if curl --noproxy "*" -fsS -o /dev/null "$url"; then ok=true; break; fi
        sleep 5
    done
    $ok || { echo "$url does not answer, see: journalctl -u wildfly" >&2; exit 1; }
    echo "   $url"
done
echo "Deployed. Farmer https://farmer.$DOMAIN   Admin https://admin.$DOMAIN"
