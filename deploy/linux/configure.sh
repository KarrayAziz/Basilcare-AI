#!/usr/bin/env bash
# Applies /etc/basilcare/basilcare.conf: local name resolution, MQTT certificates, accounts and ACL,
# the WildFly, Node-RED and assistant environments, the firewall and the HTTPS certificate (Let's Encrypt).
# Safe to run again after changing the settings. Run as root: sudo bash configure.sh
#
# What is reachable from the Internet afterwards (ufw): 22 (SSH), 80 and 443 (WildFly: both PWAs, the
# API and the IAM; 80 only redirects to HTTPS) and 8883 (MQTT over TLS, for the Raspberry Pi gateways).
# MongoDB, Mosquitto's 1883, WildFly's management port, the assistant (8090) and Node-RED (no port at all)
# stay on this machine.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
CONF=/etc/basilcare/basilcare.conf
MQTT_DIR=/etc/basilcare/mqtt

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo bash $0" >&2; exit 1; }
[ -f "$CONF" ] || { echo "Missing $CONF (run install.sh first)" >&2; exit 1; }
# shellcheck source=basilcare.conf.example
. "$CONF"
for v in DOMAIN LETSENCRYPT_EMAIL ADMIN_PASSWORD INGEST_KEY KEYSTORE_PASSWORD NODE_RED_CREDENTIAL_SECRET ASSISTANT_SERVICE_KEY MQTT_DEVICES; do
    [ -n "${!v:-}" ] || { echo "Set $v in $CONF" >&2; exit 1; }
done
[ "$DOMAIN" != your-domain.tld ] || { echo "Set DOMAIN in $CONF" >&2; exit 1; }
[ "${#ASSISTANT_SERVICE_KEY}" -ge 24 ] || { echo "ASSISTANT_SERVICE_KEY must have 24 characters or more" >&2; exit 1; }
for device in $MQTT_DEVICES; do
    [ -n "${device#*:}" ] && [ "${device#*:}" != "$device" ] \
        || { echo "MQTT_DEVICES: '$device' has no password (expected device_id:password)" >&2; exit 1; }
done
NAMES="farmer.$DOMAIN admin.$DOMAIN api.$DOMAIN iam.$DOMAIN mqtt.$DOMAIN"

echo "== the server reaches its own names locally (API -> IAM keys, Node-RED -> API)"
sed -i '/# basilcare$/d' /etc/hosts
echo "127.0.0.1 $NAMES # basilcare" >> /etc/hosts

echo "== MQTT certificates ($MQTT_DIR): a private authority, copied to each Raspberry Pi"
if [ ! -f "$MQTT_DIR/ca.key" ]; then
    openssl req -x509 -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -sha384 -days 825 \
        -subj "/O=BasilCare/CN=BasilCare MQTT CA" -keyout "$MQTT_DIR/ca.key" -out "$MQTT_DIR/ca.crt"
fi
if [ ! -f "$MQTT_DIR/server.crt" ] || ! openssl x509 -in "$MQTT_DIR/server.crt" -noout -ext subjectAltName | grep -q "DNS:mqtt.$DOMAIN"; then
    openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
        -subj "/O=BasilCare/CN=mqtt.$DOMAIN" -keyout "$MQTT_DIR/server.key" -out "$MQTT_DIR/server.csr"
    openssl x509 -req -in "$MQTT_DIR/server.csr" -CA "$MQTT_DIR/ca.crt" -CAkey "$MQTT_DIR/ca.key" -CAcreateserial \
        -days 825 -sha384 -out "$MQTT_DIR/server.crt" \
        -extfile <(printf 'subjectAltName=DNS:mqtt.%s\nextendedKeyUsage=serverAuth\n' "$DOMAIN")
    rm -f "$MQTT_DIR/server.csr"
fi
chown root:mosquitto "$MQTT_DIR/server.key" "$MQTT_DIR/server.crt" "$MQTT_DIR/ca.crt"
chmod 640 "$MQTT_DIR/server.key"
chmod 644 "$MQTT_DIR/server.crt" "$MQTT_DIR/ca.crt"
chmod 600 "$MQTT_DIR/ca.key"

echo "== Mosquitto: 127.0.0.1:1883 for the API and Node-RED, 8883 (TLS, one login per device) for the Pis"
passwd_file=/etc/mosquitto/basilcare.passwd
: > "$passwd_file"
for device in $MQTT_DEVICES; do
    mosquitto_passwd -b "$passwd_file" "${device%%:*}" "${device#*:}"
done
chown root:mosquitto "$passwd_file"
chmod 640 "$passwd_file"
# docs/mqtt-contract.md section 9: the user name is the device id, a device only uses its own topics.
cat > /etc/mosquitto/basilcare.acl <<'ACL'
pattern write basilcare/v1/%u/telemetry/#
pattern write basilcare/v1/%u/status
pattern write basilcare/v1/%u/pump/state
pattern write basilcare/v1/%u/screening
pattern write basilcare/v1/%u/camera/live
pattern read basilcare/v1/%u/pump/cmd
ACL
cat > /etc/mosquitto/conf.d/basilcare.conf <<MOSQ
per_listener_settings true

# The API (pump commands) and Node-RED (ingestion) on this machine; never reachable from outside.
listener 1883 127.0.0.1
allow_anonymous true

# Raspberry Pi gateways: MQTT over TLS, one login per device, only its own topics.
listener 8883
allow_anonymous false
password_file $passwd_file
acl_file /etc/mosquitto/basilcare.acl
cafile $MQTT_DIR/ca.crt
certfile $MQTT_DIR/server.crt
keyfile $MQTT_DIR/server.key
tls_version tlsv1.2
MOSQ
systemctl enable mosquitto
systemctl restart mosquitto

echo "== WildFly environment (/etc/basilcare/wildfly.env)"
umask 027
cat > /etc/basilcare/wildfly.env <<ENV
JAVA_OPTS=-Xms256m -Xmx${WILDFLY_HEAP:-1g} -XX:MetaspaceSize=96M -XX:MaxMetaspaceSize=320m -Djava.net.preferIPv4Stack=true -Djava.awt.headless=true
TZ=Africa/Tunis
TLS_KEYSTORE_PASSWORD=$KEYSTORE_PASSWORD
JNOSQL_MONGODB_HOST=localhost:27017
JWT_JWKS_URL=https://iam.$DOMAIN/jwk
TENANT_FARMER_REDIRECT=https://farmer.$DOMAIN/
TENANT_ADMIN_REDIRECT=https://admin.$DOMAIN/
ADMIN_PASSWORD=$ADMIN_PASSWORD
INGEST_KEY=$INGEST_KEY
MQTT_BROKER_URL=tcp://127.0.0.1:1883
ASSISTANT_URL=http://127.0.0.1:8090/ask
ASSISTANT_SERVICE_KEY=$ASSISTANT_SERVICE_KEY
ENV
chown root:wildfly /etc/basilcare/wildfly.env

echo "== Node-RED environment (/etc/basilcare/node-red.env)"
cat > /etc/basilcare/node-red.env <<ENV
TZ=Africa/Tunis
MQTT_HOST=127.0.0.1
MQTT_PORT=1883
API_URL=https://api.$DOMAIN/api/
INGEST_KEY=$INGEST_KEY
NODE_RED_CREDENTIAL_SECRET=$NODE_RED_CREDENTIAL_SECRET
ENV
chown root:nodered /etc/basilcare/node-red.env

echo "== assistant environment (/etc/basilcare/assistant.env, read by systemd as root)"
cat > /etc/basilcare/assistant.env <<ENV
ASSISTANT_SERVICE_KEY=$ASSISTANT_SERVICE_KEY
GEMINI_API_KEY=${GEMINI_API_KEY:-}
GEMINI_MODEL=${GEMINI_MODEL:-gemini-3.1-flash-lite}
ENV
chmod 600 /etc/basilcare/assistant.env
umask 022

echo "== firewall: SSH, HTTP/HTTPS (WildFly) and MQTT over TLS only"
ufw allow OpenSSH >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw allow 8883/tcp >/dev/null
ufw --force enable

echo "== HTTPS certificate (Let's Encrypt; port 80 must be reachable)"
hook=/etc/letsencrypt/renewal-hooks/deploy/basilcare.sh
install -D -m 755 "$HERE/certbot-deploy-hook.sh" "$hook"
domains=()
for name in farmer admin api iam; do domains+=(-d "$name.$DOMAIN"); done
# The bare domain too when it points here: HSTS preloading (hstspreload.org) checks https://$DOMAIN.
# WildFly's default host answers it (the Farmer PWA) with the HSTS header, and port 80 redirects to it.
if getent ahostsv4 "$DOMAIN" >/dev/null; then
    domains+=(-d "$DOMAIN")
else
    echo "   $DOMAIN has no DNS record: certificate without the bare domain (no HSTS preloading)"
fi
certbot certonly --standalone --non-interactive --agree-tos -m "$LETSENCRYPT_EMAIL" \
    --cert-name basilcare --expand --keep-until-expiring "${domains[@]}" \
    --pre-hook "systemctl stop wildfly" --post-hook "systemctl start wildfly"
# the hook directory only runs on renewals: convert the current certificate now
RENEWED_LINEAGE=/etc/letsencrypt/live/basilcare bash "$hook"

systemctl restart wildfly
echo
echo "Configured for $DOMAIN. Each Raspberry Pi needs $MQTT_DIR/ca.crt and connects to mqtt.$DOMAIN:8883"
echo "with its device id as user name. Next: deploy the application (GitHub Actions > Deploy)."
