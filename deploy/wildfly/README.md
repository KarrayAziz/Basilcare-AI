# WildFly hosting: everything is served by WildFly

WildFly is the only server reachable from the network. It serves both PWAs, the API and the IAM over
HTTPS, each part on its own Undertow virtual host, configured by the course's CI/CD scripts:

| Host | Content | Script | Properties |
|---|---|---|---|
| `farmer.<domain>` (default host) | Farmer PWA (`frontends/frontoffice`) | `default-host.cli` | `default-host-<env>.properties` |
| `admin.<domain>` | Admin PWA (`frontends/backoffice`) | `add-host.cli` | `admin-host-<env>.properties` |
| `api.<domain>` | `api-1.0.war`, resources under `/api` (`https://api.<domain>/api/health`) | `add-api.cli` | `api-<env>.properties` |
| `iam.<domain>` | `iam-1.0.war` at the root (`https://iam.<domain>/jwk`) | `add-api.cli` | `iam-<env>.properties` |
| all | HTTPS listener with the PKCS#12 certificate | `https.cli` | `https-<env>.properties` |

`<domain>` is `basilcare.test` on a laptop (`*-dev.properties.example`) and the server's domain in
production (`*-prod.properties.example`, where `your-domain.tld` is replaced by `DOMAIN`).

`default-host.cli`, `add-host.cli` and `add-api.cli` are the scripts supplied by the course, **unchanged**
(the same files as team GreenPilot's `setup/wildfly`). They give every host: HSTS on port 443, a redirect
from port 80 to HTTPS, `Cache-Control: private,no-cache`, `X-Content-Type-Options: nosniff`, and the
CORS headers, sent only when the `Origin` is an `https://` origin under the domain. That is why the WARs
no longer have their own CORS filter, and why WildFly listens on the standard ports 80 and 443 (the
rules match on the port number). The front-end hosts also get the SPA fallback (a 404 returns `index.html`).
`add-api.cli` serves `${api.name}-${api.version}.war`, hence the Maven `finalName` `api-1.0` and `iam-1.0`.

Our own additions:

| File | Role |
|---|---|
| [`configure-hosts.sh`](configure-hosts.sh) | runs the scripts against a running WildFly, in order: `reset-hosts.cli`, `https.cli`, `default-host.cli`, `add-host.cli` (admin), `add-api.cli` (api), `add-api.cli` (iam), reload. Used by the laptop container, the server's `deploy.sh` and the hosting CI, so the configuration always comes from Git |
| [`reset-hosts.cli`](reset-hosts.cli) | removes what the course scripts add, so they can be applied again (adapted from GreenPilot's) |
| [`https.cli`](https.cli) | Elytron key store, key manager and TLS 1.3/1.2 context on the `https` listener. The password stays an expression (`${env.TLS_KEYSTORE_PASSWORD}`): it is never written into `standalone.xml` |
| [`latest-version.sh`](latest-version.sh) | prints the latest final WildFly release (GitHub's "latest release" of `wildfly/wildfly`) |
| [`dev-cert.sh`](dev-cert.sh) | laptop/CI only: self-signed certificate for the four names, plus a JVM truststore so the API can read `https://iam.<domain>/jwk` |
| [`Dockerfile`](Dockerfile), [`start.sh`](start.sh) | laptop only: the same layout in a container (see below) |

## Which WildFly

Always the latest final release, found automatically:

- **Server**: each run of the Deploy workflow asks `latest-version.sh`; when it differs from the installed
  release, `deploy/linux/deploy.sh` installs it with `install-wildfly.sh` (SHA-1 checked), switches
  `/opt/wildfly`, applies the host scripts again and keeps the previous release for a rollback.
- **CI**: [`hosting-ci.yml`](../../.github/workflows/hosting-ci.yml) deploys an older release, then
  upgrades to the latest, with the server's scripts; it also runs every Monday, so a new WildFly release
  is tested before the next deployment uses it.
- **Laptop**: the image is built `FROM quay.io/wildfly/wildfly:latest-jdk25`, and `start.sh` builds with
  `--pull`.

## Laptop

`deploy/compose.yaml` builds an image with the WARs, both PWAs (in `/var/opt/wildfly/www`, as on the
server) and this folder. The `certs` service runs `dev-cert.sh` once. [`start.sh`](start.sh) starts WildFly
on ports 80 and 443, then runs `configure-hosts.sh dev`. Compose gives the container the four names as
network aliases, so Node-RED and the API reach WildFly by its public names, like on the server. The
browser needs them in the hosts file:

```
127.0.0.1  farmer.basilcare.test admin.basilcare.test api.basilcare.test iam.basilcare.test
```

The root `start.sh` offers to add that line and to trust `deploy/certs/basilcare.crt` (without it the site
works after accepting the warning, but service workers, so installation and offline use, do not).
The development override (`deploy/compose.dev.yaml`) mounts the local WARs, the front-end folders and this
folder over the copies in the image.

## Login, installation and offline behavior

- The API and the IAM addresses come from [`scripts/config.js`](../../frontends/frontoffice/scripts/config.js):
  the page's host name without its first label is the domain, so the same files work everywhere.
- Each app returns from the IAM to its own root (`https://farmer.<domain>/`, `https://admin.<domain>/`):
  `TENANT_FARMER_REDIRECT` and `TENANT_ADMIN_REDIRECT` on the server, `basilcare.test` by default.
- The apps are now different origins, so their storage and service workers are fully separate. Workers only
  handle their own host: API and IAM answers are never served from a cache.

## Verification

```bash
node frontends/frontoffice/test/hosting.test.mjs     # config.js, callbacks, session and cache isolation
python3 deploy/hosting_smoke_test.py                 # hosts, HTTPS only, CORS, both PKCE sign-ins
```

## Provenance

`default-host.cli`, `add-host.cli` and `add-api.cli` and the `.properties` layout are the CI/CD scripts
supplied by Mohamed-Bécha Kaâniche, used without modification (copied from team GreenPilot's repository,
whose ATTRIBUTION.md declares them unmodified). The deployment kit follows GreenPilot's (Mohamed Ali El
Filali, Mahdi Fakhfakh). Claude (Anthropic) assisted Amir Triki with the adaptation to BasilCare, the
scripts, the tests and this documentation.
