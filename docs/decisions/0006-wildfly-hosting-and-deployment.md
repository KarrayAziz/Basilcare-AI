# ADR 0006: WildFly serves everything, one host per part, installed directly on the server

**Status:** proposed · **Date:** 2026-11-29

## Context

The professor's review of the deployment asked for:

1. the latest WildFly release, detected and applied by the pipeline;
2. no Node.js exposed: everything served through WildFly, to reduce the attack surface. Node.js is only a
   build/test tool, never a production server;
3. only WildFly exposed, configured for `your-domain.tld` with the course's `add-host` configuration;
4. HTTPS in production;
5. a deployment like team GreenPilot's (Mohamed Ali El Filali, Mahdi Fakhfakh), whose kit the course accepted;
6. clean pipeline scripts.

Until now WildFly ran in a Docker image published to GHCR, both PWAs and the WARs shared one origin with
paths (`/farmer/`, `/admin/`, `/api/`, `/iam/`) through an adapted copy of the course scripts, the
certificate was self-signed everywhere, and Compose published Node-RED (1880) and Mosquitto (1883) on
every interface.

## Decision

- **The course's scripts, unchanged.** `default-host.cli`, `add-host.cli` and `add-api.cli` configure one
  Undertow virtual host per part: `farmer.<domain>` (default host), `admin.<domain>`, `api.<domain>`
  (`api-1.0.war`, resources under `/api`) and `iam.<domain>` (`iam-1.0.war`). They also provide HSTS, the
  port 80 redirect, `nosniff`, `Cache-Control` and CORS for `https://*.<domain>`, so the WARs lose their
  own CORS filters. `deploy/wildfly/configure-hosts.sh` runs them, with `-dev` or `-prod` properties,
  everywhere: laptop container, CI and server.
- **The server is an Ubuntu VM without Docker**, as in GreenPilot's kit (`deploy/linux`): WildFly as a
  systemd service on ports 80 and 443, MongoDB and Mosquitto's backend listener on 127.0.0.1, Mosquitto
  on 8883 with TLS, one login per Pi and the contract §9 ACL, `ufw` allowing only 22, 80, 443 and 8883,
  and Let's Encrypt for HTTPS. `.github/workflows/deploy.yml` builds, tests and deploys over SSH.
- **Latest WildFly, automatically.** `deploy/wildfly/latest-version.sh` reads GitHub's latest release.
  `deploy.sh` installs it when it differs from the server's (`install-wildfly.sh`: SHA-1 checked, previous
  release kept for a rollback) and then applies the host scripts again. `hosting-ci.yml` deploys an
  older release and upgrades to the latest with these same scripts, also every Monday.
- **Node-RED stays the ingestion bridge (ADR 0002) but serves nothing.** On the server it runs headless
  (`httpAdminRoot` and `httpNodeRoot` false: no HTTP port at all). On a laptop its editor is published
  on 127.0.0.1 only. The PWAs are static files served by WildFly; Node.js only runs tests in CI.
- **The farmer assistant** (Python, `iot/ai/service`) is never exposed either: an internal Compose service on
  a laptop, the `basilcare-assistant` systemd service on `127.0.0.1:8090` on the server, called only by
  the API with its service key.
- **The laptop keeps Docker** (`start.sh`), with the same layout: image built `FROM` the latest WildFly
  image, the same host scripts with the `-dev` properties (`*.basilcare.test`), only ports 80 and 443
  published, and Compose network aliases so containers reach WildFly by its public names.

## Alternatives considered

- **Keep one origin with paths.** Simpler DNS and certificates, but it modifies the course scripts, and the
  review asked for the `add-host` configuration.
- **Keep Docker on the server.** Valid, but it would differ from the accepted reference (GreenPilot), and
  `ufw` plus systemd make "only WildFly exposed" easy to show (`ss -tlnp`).
- **Move the MQTT-to-API bridge into the API, or Node-RED onto the Pi**, so the server runs no Node.js at
  all. It contradicts scope §4.1 and ADR 0002 and changes Leith's component; a headless Node-RED already
  has no network surface. To reconsider if the course requires no Node.js process on the server.

## Consequences

- Four names per environment: the laptop's hosts file needs `farmer.`, `admin.`, `api.` and
  `iam.basilcare.test` (`start.sh` offers to add them); the server's DNS needs those plus `mqtt.`.
- The PWAs and the API are different origins; the frontends find `api.` and `iam.` from their own host
  name (`scripts/config.js`). The API reads the IAM keys at `https://iam.<domain>/jwk`, so a self-signed
  certificate must be in the JVM truststore (`dev-cert.sh` makes one for laptops and CI).
- The WAR file names are `api-1.0.war` and `iam-1.0.war` (`add-api.cli` serves `<name>-<version>.war`).
- The GHCR image and `release.yml` are gone: laptops build the image (a few minutes the first time).
- Let's Encrypt renewal stops WildFly for a few seconds every 60 days (standalone check on port 80).
