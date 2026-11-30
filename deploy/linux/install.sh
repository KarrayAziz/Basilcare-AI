#!/usr/bin/env bash
# One-time installation of the BasilCare server on Ubuntu 24.04:
#   Java 25, the latest WildFly (systemd service), MongoDB 8 (127.0.0.1 only), Mosquitto, certbot,
#   Node.js + Node-RED (headless, no port), the farmer assistant (Python, 127.0.0.1 only),
#   firewall tools, swap on small VMs.
# Run as root from a copy of the repository's deploy/ folder:  sudo bash deploy/linux/install.sh
# Next step: fill in /etc/basilcare/basilcare.conf, then run configure.sh.
set -euo pipefail

JAVA_MAJOR=25
MONGODB_SERIES=8.0
NODE_MAJOR=22
NODE_RED_VERSION=4.0.9   # same as deploy/compose.yaml
HERE=$(cd "$(dirname "$0")" && pwd)

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo bash $0" >&2; exit 1; }
. /etc/os-release
[ "${VERSION_CODENAME:-}" = noble ] || echo "Warning: written for Ubuntu 24.04 (noble), this is ${PRETTY_NAME:-unknown}." >&2

echo "== packages"
apt-get update
apt-get install -y curl gnupg ca-certificates rsync openssl ufw python3 mosquitto mosquitto-clients certbot

echo "== Java $JAVA_MAJOR (Eclipse Temurin)"
if ! java -version 2>&1 | grep -q "version \"$JAVA_MAJOR"; then
    curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public | gpg --dearmor --yes -o /usr/share/keyrings/adoptium.gpg
    echo "deb [signed-by=/usr/share/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb $VERSION_CODENAME main" \
        > /etc/apt/sources.list.d/adoptium.list
    apt-get update
    apt-get install -y "temurin-$JAVA_MAJOR-jdk"
fi

echo "== MongoDB $MONGODB_SERIES (listens on 127.0.0.1 only)"
if ! command -v mongod >/dev/null; then
    curl -fsSL "https://www.mongodb.org/static/pgp/server-$MONGODB_SERIES.asc" | gpg --dearmor --yes -o "/usr/share/keyrings/mongodb-server-$MONGODB_SERIES.gpg"
    echo "deb [ arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-$MONGODB_SERIES.gpg ] https://repo.mongodb.org/apt/ubuntu $VERSION_CODENAME/mongodb-org/$MONGODB_SERIES multiverse" \
        > "/etc/apt/sources.list.d/mongodb-org-$MONGODB_SERIES.list"
    apt-get update
    apt-get install -y mongodb-org
fi
systemctl enable --now mongod

echo "== Node.js $NODE_MAJOR and Node-RED $NODE_RED_VERSION (headless: no editor, no port)"
if ! node --version 2>/dev/null | grep -q "^v$NODE_MAJOR\."; then
    curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor --yes -o /usr/share/keyrings/nodesource.gpg
    echo "deb [signed-by=/usr/share/keyrings/nodesource.gpg] https://deb.nodesource.com/node_$NODE_MAJOR.x nodistro main" \
        > /etc/apt/sources.list.d/nodesource.list
    apt-get update
    apt-get install -y nodejs
fi
if ! node-red --help 2>/dev/null | grep -q "Node-RED v$NODE_RED_VERSION"; then
    npm install --global --omit=dev --no-fund --no-audit "node-red@$NODE_RED_VERSION"
fi
id nodered >/dev/null 2>&1 || useradd --system --home-dir /var/lib/basilcare/node-red --shell /usr/sbin/nologin nodered
install -d -m 750 -o nodered -g nodered /var/lib/basilcare/node-red
install -m 644 "$HERE/node-red.service" /etc/systemd/system/node-red.service

echo "== farmer assistant (Python standard library only, 127.0.0.1:8090)"
install -d -m 755 /opt/basilcare/assistant
install -m 644 "$HERE/assistant.service" /etc/systemd/system/basilcare-assistant.service

echo "== WildFly (latest release) in /opt/wildfly"
if [ ! -f /opt/wildfly/jboss-modules.jar ]; then
    bash "$HERE/install-wildfly.sh" latest
fi
install -d -o wildfly -g wildfly /var/opt/wildfly/www /var/opt/wildfly/www/farmer /var/opt/wildfly/www/admin
systemctl daemon-reload

echo "== swap (small VMs)"
mem_kb=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
if [ "$mem_kb" -lt 3000000 ] && [ -z "$(swapon --show --noheadings)" ]; then
    fallocate -l 2G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "== settings (/etc/basilcare)"
install -d -m 751 /etc/basilcare
install -d -m 750 -o root -g wildfly /etc/basilcare/tls /etc/basilcare/wildfly
install -d -m 755 /etc/basilcare/mqtt
if [ ! -f /etc/basilcare/basilcare.conf ]; then
    install -m 600 "$HERE/basilcare.conf.example" /etc/basilcare/basilcare.conf
fi

echo
echo "Installed. Next: fill in /etc/basilcare/basilcare.conf, then run: sudo bash $HERE/configure.sh"
