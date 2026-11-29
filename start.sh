#!/usr/bin/env bash
# Start the whole BasilCare platform on this computer (macOS, Linux or Windows Git Bash).
# Only Docker Desktop is required: Java, Maven, Node and Python are NOT needed.
#
#   bash start.sh                  # build the WildFly image (latest WildFly release) and start everything
#   bash start.sh --no-simulator   # without the virtual Raspberry Pi
#   bash stop.sh                   # stop (bash stop.sh --reset also deletes the data)
#
# The first run creates deploy/.env with random secrets, asks to add the site's names to the
# hosts file, and offers to trust the self-signed HTTPS certificate (each step needs your password).
# Like the server, only WildFly is reachable from the network (ports 80 and 443).
set -euo pipefail
cd "$(dirname "$0")"

DOMAIN=basilcare.test
NAMES="farmer.$DOMAIN admin.$DOMAIN api.$DOMAIN iam.$DOMAIN"
SIMULATOR=1
for arg in "$@"; do
    case "$arg" in
        --no-simulator) SIMULATOR=0 ;;
        --build) ;;   # the image is always built now; accepted so older instructions still work
        -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
        *) echo "unknown option $arg (see: bash start.sh --help)"; exit 2 ;;
    esac
done

say() { printf '\n== %s\n' "$*"; }
ask() {   # yes/no question; "no" when there is no terminal (scripts, CI)
    local answer
    (exec </dev/tty) 2>/dev/null || return 1
    read -r -p "$1 [y/N] " answer </dev/tty || return 1
    [ "$answer" = y ] || [ "$answer" = Y ]
}
random() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32; }
env_value() { sed -n "s/^$1=//p" deploy/.env | tail -n 1; }

case "$(uname -s)" in
    Darwin) OS=mac ;;
    MINGW*|MSYS*|CYGWIN*) OS=windows; export MSYS_NO_PATHCONV=1 ;;
    *) OS=linux ;;
esac

say "Docker"
if ! docker info >/dev/null 2>&1; then
    echo "Docker is not running. Install/start Docker Desktop (https://www.docker.com/products/docker-desktop/) and retry."
    exit 1
fi
docker compose version

say "Configuration (deploy/.env)"
if [ ! -f deploy/.env ]; then
    sed -e "s|^INGEST_KEY=.*|INGEST_KEY=$(random)|" \
        -e "s|^ADMIN_PASSWORD=.*|ADMIN_PASSWORD=$(random)|" \
        -e "s|^NODE_RED_CREDENTIAL_SECRET=.*|NODE_RED_CREDENTIAL_SECRET=$(random)|" \
        -e "s|^TLS_KEYSTORE_PASSWORD=.*|TLS_KEYSTORE_PASSWORD=$(random)|" \
        deploy/.env.example > deploy/.env
    chmod 600 deploy/.env
    echo "created deploy/.env with random secrets"
else
    echo "using the existing deploy/.env"
fi
# Add a dedicated service credential to existing configs without touching user/API passwords.
if [ -z "$(env_value ASSISTANT_SERVICE_KEY)" ]; then
    assistant_config="$(mktemp)"
    awk '!/^ASSISTANT_SERVICE_KEY=/' deploy/.env > "$assistant_config"
    printf '\nASSISTANT_SERVICE_KEY=%s\n' "$(random)" >> "$assistant_config"
    cat "$assistant_config" > deploy/.env
    rm -f "$assistant_config"
fi

say "Hosts file ($NAMES -> 127.0.0.1)"
if [ "$OS" = windows ]; then HOSTS_FILE=/c/Windows/System32/drivers/etc/hosts; else HOSTS_FILE=/etc/hosts; fi
missing=""
for name in $NAMES; do
    grep -Eq "^[[:space:]]*127\.0\.0\.1[[:space:]]+([^#]*[[:space:]])?$name([[:space:]]|$)" "$HOSTS_FILE" || missing="$missing $name"
done
if [ -z "$missing" ]; then
    echo "already present in $HOSTS_FILE"
elif [ "$OS" = windows ]; then
    echo "Missing:$missing. Add this line to C:\\Windows\\System32\\drivers\\etc\\hosts (as administrator):"
    echo "    127.0.0.1  $NAMES"
    if ask "Open an administrator prompt that adds it now?"; then
        powershell.exe -NoProfile -Command "Start-Process powershell -Verb RunAs -Wait -ArgumentList '-NoProfile -Command Add-Content -Path C:\Windows\System32\drivers\etc\hosts -Value ''127.0.0.1  $NAMES'''"
    fi
else
    echo "Missing:$missing. The browser needs them to open https://farmer.$DOMAIN."
    if ask "Add '127.0.0.1  $NAMES' to $HOSTS_FILE now (sudo)?"; then
        printf '127.0.0.1  %s\n' "$NAMES" | sudo tee -a "$HOSTS_FILE" >/dev/null
        [ "$OS" = mac ] && sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder 2>/dev/null || true
    fi
fi

COMPOSE=(docker compose -f deploy/compose.yaml)
[ "$SIMULATOR" = 1 ] && COMPOSE+=(--profile demo)

say "Building the WildFly image with the latest WildFly release (a few minutes the first time)"
"${COMPOSE[@]}" build --pull wildfly

say "Starting the stack"
"${COMPOSE[@]}" up -d --no-build --remove-orphans
# Python imports the read-only source mount once. Compose may keep this container
# unchanged after a code update, even when --build replaced the WildFly image.
"${COMPOSE[@]}" restart assistant

say "Waiting for WildFly (the first start takes one or two minutes)"
if ! bash deploy/wait_ready.sh "$DOMAIN" 80; then
    echo "Last log lines:"
    "${COMPOSE[@]}" logs --tail 60 wildfly
    exit 1
fi

say "HTTPS certificate"
mkdir -p deploy/certs
"${COMPOSE[@]}" cp wildfly:/opt/jboss/wildfly/certs/basilcare.crt deploy/certs/basilcare.crt >/dev/null
echo "self-signed certificate for $NAMES saved to deploy/certs/basilcare.crt"
case "$OS" in
    mac)
        if security verify-cert -q -c deploy/certs/basilcare.crt -p ssl -s "farmer.$DOMAIN" >/dev/null 2>&1; then
            echo "already trusted by macOS"
        elif ask "Trust it in the macOS keychain, so browsers show no warning and the PWAs can be installed (sudo)?"; then
            sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain deploy/certs/basilcare.crt
            echo "trusted; restart the browser if it was open"
        fi ;;
    windows)
        if ask "Trust it for your Windows user, so browsers show no warning (a confirmation dialog opens)?"; then
            certutil -user -addstore Root "$(cygpath -w deploy/certs/basilcare.crt 2>/dev/null || echo deploy\\certs\\basilcare.crt)" >/dev/null
            echo "trusted; restart the browser if it was open"
        fi ;;
    *)
        echo "To remove browser warnings, import deploy/certs/basilcare.crt as a trusted authority in your browser." ;;
esac
echo "(Without trusting it the site still works after accepting the browser warning, but the PWAs cannot be installed or used offline.)"

cat <<EOF

BasilCare is running.

  Farmer app         https://farmer.$DOMAIN/
  Administrator app  https://admin.$DOMAIN/
  API health         https://api.$DOMAIN/api/health
  IAM public keys    https://iam.$DOMAIN/jwk
  Node-RED editor    http://localhost:1880   (this computer only)

  Administrator login:  admin / $(env_value ADMIN_PASSWORD)
  (set when the database is first created; after "bash stop.sh --reset" a new start uses it again)
EOF
if [ "$SIMULATOR" = 1 ]; then
    cat <<EOF
  Virtual Raspberry Pi "basil-sim-01" is publishing (pH drift fault). Register it once in the
  admin app (Devices) to see its readings and incidents, or run the full acceptance test:
    python3 deploy/smoke_test.py --password "\$(sed -n 's/^ADMIN_PASSWORD=//p' deploy/.env)"
EOF
fi
echo
echo "Stop with: bash stop.sh"
