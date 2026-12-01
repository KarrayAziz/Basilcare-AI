# deploy

How BasilCare is deployed. **WildFly serves everything** (both PWAs, the API and the IAM, over HTTPS),
each part on its own host configured by the course's WildFly scripts, and it is the only web server
reachable from the Internet. The deployment follows team GreenPilot's kit: WildFly installed on an
Ubuntu VM, a GitHub Actions workflow that deploys over SSH, Let's Encrypt for HTTPS.

```
                GitHub Actions (Deploy)                            the VM (Ubuntu 24.04)
  tests -> WARs + PWAs + scripts -- scp/ssh -->  deploy.sh   WildFly (latest) :80 -> :443   farmer./admin./api./iam.<domain>
                                                             MongoDB 127.0.0.1:27017
  Raspberry Pi (basil-pi-01) ---- MQTT over TLS :8883 ---->  Mosquitto (127.0.0.1:1883 for the API and Node-RED)
                                                             Node-RED, headless (no port): MQTT -> https://api.<domain>/api/ingest
                                                             farmer assistant 127.0.0.1:8090 (called only by the API) -> Gemini
```

| Port open on the VM | Who uses it |
|---|---|
| 443 | browsers: `https://farmer.<domain>`, `https://admin.<domain>`, `https://api.<domain>/api`, `https://iam.<domain>` (WildFly) |
| 80 | WildFly, only to redirect to HTTPS (and for Let's Encrypt's check) |
| 8883 | the Raspberry Pi gateways: MQTT over TLS, one login per device, only its own topics |
| 22 | SSH (the Deploy workflow; restrict it to your own address in Azure) |

MongoDB, Mosquitto's 1883, WildFly's management port 9990, the farmer assistant (8090) and Node-RED stay on the VM. Node.js never
serves anything: the PWAs are static files served by WildFly, and Node-RED runs headless (no editor,
no port). Node.js is only used by CI to test the frontends and the flow.

## Files

| File | Role |
|---|---|
| [`wildfly/`](wildfly/README.md) | the course's host scripts (`default-host.cli`, `add-host.cli`, `add-api.cli`, unchanged), their `-dev`/`-prod` properties, `configure-hosts.sh`, `latest-version.sh` |
| [`linux/install.sh`](linux/install.sh) | once: Java 25, the latest WildFly (systemd), MongoDB 8, Mosquitto, Node-RED, certbot, swap on small VMs |
| [`linux/basilcare.conf.example`](linux/basilcare.conf.example) | the server settings (domain, passwords, Pi logins), copied to `/etc/basilcare/basilcare.conf` |
| [`linux/configure.sh`](linux/configure.sh) | applies the settings: names, MQTT certificates/accounts/ACL, WildFly and Node-RED environments, firewall, Let's Encrypt |
| [`linux/install-wildfly.sh`](linux/install-wildfly.sh) | installs a WildFly release (SHA-1 checked), switches `/opt/wildfly`, keeps the previous one for a rollback |
| [`linux/deploy.sh`](linux/deploy.sh) | deploys a release: WildFly upgrade if needed, PWAs, WARs, host scripts, Node-RED flow, HTTPS health check |
| [`linux/certbot-deploy-hook.sh`](linux/certbot-deploy-hook.sh) | turns each new certificate into the keystore used by `wildfly/https.cli` |
| [`linux/wildfly.service`](linux/wildfly.service), [`linux/node-red.service`](linux/node-red.service), [`linux/assistant.service`](linux/assistant.service) | systemd units (WildFly allowed to use ports 80 and 443; Node-RED headless; the farmer assistant on 127.0.0.1:8090, unprivileged) |
| [`assemble-release.sh`](assemble-release.sh) | builds the release folder (used by `deploy.yml` and the hosting CI) |
| [`compose.yaml`](compose.yaml), [`compose.dev.yaml`](compose.dev.yaml), [`.env.example`](.env.example), [`mosquitto/`](mosquitto/mosquitto.conf), [`wait_ready.sh`](wait_ready.sh) | the same layout on a laptop with Docker (root `start.sh`) |
| [`smoke_test.py`](smoke_test.py), [`hosting_smoke_test.py`](hosting_smoke_test.py) | end-to-end demo path (scope §8.4); hosting, HTTPS, CORS and both PKCE sign-ins |

The production values (domain, passwords) only exist on the server, in `/etc/basilcare/`. Nothing secret is in Git.

## Which WildFly version

Always the latest final release. [`wildfly/latest-version.sh`](wildfly/latest-version.sh) reads it from
GitHub (`wildfly/wildfly`, "latest release"). Every run of the Deploy workflow uses it; when the server runs
an older release, `deploy.sh` installs the new one, applies the host scripts again and keeps the previous
release in `/opt/wildfly-<version>`. To roll back, run the workflow with `wildfly_version` set to it.
[`hosting-ci.yml`](../.github/workflows/hosting-ci.yml) deploys an older release then upgrades to the latest
with these same scripts, on every change and every Monday, so a new WildFly is tested before it is deployed.

## 1. Create the VM (Azure)

- Ubuntu Server 24.04 LTS, a region in Europe. Size: B2s (4 GB) is comfortable; a 1 GB size works with the swap
  that `install.sh` adds and `WILDFLY_HEAP=1g`.
- Authentication: SSH public key. Note the admin user name (e.g. `azureuser`).
- Static public IP, so the address survives a stop/start.
- Inbound port rules: 22, 80, 443 and 8883. Nothing else. Port 22 must stay reachable by the GitHub
  Actions runners (their addresses change), so it is protected by key-only login rather than by source address.
- Turn on auto-shutdown (not offered in every region) and a budget alert.
- Some sizes are unavailable on student or trial subscriptions in some regions: try another European region,
  or another 4 GB size (e.g. B2als_v2).

## 2. Domain names

Use a domain of your own, with one sub-name per part directly under it: `farmer.`, `admin.`, `api.`, `iam.`
and `mqtt.<domain>`. Do not use a shared dynamic-DNS name such as DuckDNS: its names sit two levels under a
domain you do not own, and `duckdns.org` is a public suffix, so browsers treat every DuckDNS name as a
separate site and Let's Encrypt rate-limits them.

A free domain comes with the GitHub Student Developer Pack (a `.me` from Namecheap, a `.tech`, or one from
Name.com). For Namecheap: sign in at [education.github.com](https://education.github.com), open the Namecheap
offer's **Get access by connecting your GitHub account** link (`nc.me/github/auth`), order the `.me` with your
primary GitHub e-mail, and confirm the order from the e-mail Namecheap sends. The order form requires a free
option (GitHub Pages): accept it, then delete the records it adds.

Then, in Namecheap: **Domain List > Manage > Advanced DNS**, keep no other host records and add five
**A records** (TTL automatic) pointing to the VM's static IP:

| Host | Value |
|---|---|
| `farmer` | VM public IP |
| `admin` | VM public IP |
| `api` | VM public IP |
| `iam` | VM public IP |
| `mqtt` | VM public IP |

Check with `dig +short farmer.<domain>` before running `configure.sh` (Let's Encrypt checks every name over
port 80). The domain replaces `your-domain.tld` in the [production properties](wildfly/properties/);
`deploy.sh` does it from `DOMAIN` in `basilcare.conf`.

Two more records, for the Qualys SSL Labs report:

| Type | Host | Value | Why |
|---|---|---|---|
| CAA | `@` | `0 issue "letsencrypt.org"` | only Let's Encrypt may issue certificates for the domain and its sub-names ("DNS CAA: Yes") |
| A | `@` | VM public IP | HSTS preloading: [hstspreload.org](https://hstspreload.org) checks the bare domain |

With the `@` A record, `configure.sh` adds the bare domain to the certificate; WildFly's default host answers
it (the Farmer PWA) with `Strict-Transport-Security: max-age=63072000; includeSubDomains; preload`, and port 80
redirects to it. Then submit the domain on hstspreload.org. Inclusion takes weeks to months: the browsers
ship the list with their releases, and SSL Labs shows "HSTS Preloading: Chrome …" only after that. Preloading
makes every name under the domain HTTPS-only in browsers, and removing it takes as long.

BasilCare runs at `basilcare.me` (Namecheap, Student Pack, registered until December 2027).

## 3. Install and configure (once, on the VM)

From the repository root on your PC:

```sh
scp -r deploy azureuser@<vm-ip>:~/basilcare-deploy
ssh azureuser@<vm-ip>
sudo bash ~/basilcare-deploy/linux/install.sh
sudo nano /etc/basilcare/basilcare.conf      # domain, e-mail, passwords (long random values), Pi logins, assistant keys
sudo bash ~/basilcare-deploy/linux/configure.sh
```

`configure.sh` can be run again after changing the settings. Let's Encrypt renews the certificate by itself
(certbot timer; WildFly is stopped for a few seconds while port 80 is used for the check).

## 4. GitHub secrets (Settings > Environments > `production`)

The workflow reads its secrets from the `production` environment: create it first, then add the secrets
there (repository secrets also work, but the environment keeps them out of other workflows).

| Secret | Value |
|---|---|
| `VM_HOST` | the VM's public IP (or one of its sub-names; the bare domain has no record) |
| `VM_USER` | the admin user, e.g. `azureuser` |
| `VM_SSH_KEY` | a private key allowed on the VM (make a dedicated one: `ssh-keygen -t ed25519 -f basilcare-deploy`, add `basilcare-deploy.pub` to `~/.ssh/authorized_keys` on the VM) |
| `VM_KNOWN_HOSTS` | optional: the output of `ssh-keyscan <vm-host>`, checked instead of trusting the first answer |

The workflow uses the `production` environment, which can require an approval before each deployment.

## 5. Deploy

**Continuous deployment:** every push to `main` (a merged pull request) runs the Deploy workflow: all tests,
then the release is deployed with the latest WildFly. When the push changes `deploy/wildfly`, the host scripts
are applied again automatically. Pushes that only change documentation (`*.md`, `docs/`, `postman/`) do not
deploy. To keep a human check, add required reviewers to the `production` environment: each deployment then
waits for an approval in GitHub.

**By hand:** Actions > Deploy > Run workflow. The first deployment applies the host scripts by itself; tick
**hosts** to apply them again, or set `wildfly_version` to the previous release to roll back. Every run ends
with the four hosts answering over HTTPS.

Then:

- `https://admin.<domain>`: sign in as `admin` with `ADMIN_PASSWORD`, register the gateways.
- Each Raspberry Pi: copy `/etc/basilcare/mqtt/ca.crt` from the VM, then in `iot/edge/config.toml` set
  `host = "mqtt.<domain>"`, `port = 8883`, `tls = true`, `ca_file` to that file, `username` to the device id
  (listed in `MQTT_DEVICES`) and its password in `BASILCARE_MQTT_PASSWORD`.

## Useful commands on the VM

```sh
sudo systemctl status wildfly mongod mosquitto node-red basilcare-assistant
sudo journalctl -u wildfly -f                 # WildFly log
sudo journalctl -u node-red -f                # ingestion flow
sudo ss -tlnp                                 # what listens: only 22, 80, 443, 8883 on 0.0.0.0
sudo certbot renew --dry-run                  # checks the automatic renewal
```

The host scripts are run on the VM through SSH (`jboss-cli.sh --connect` to `127.0.0.1:9990`), so no
administration port is open on the Internet.

## Laptop (Docker)

```bash
bash start.sh            # from the repository root; see the root README
```

`compose.yaml` reproduces the server: WildFly built `FROM` the latest WildFly image, the same host scripts
with the `-dev` properties (`farmer.`, `admin.`, `api.`, `iam.basilcare.test`), ports 80 and 443 only.
MongoDB, Mosquitto and the Node-RED editor listen on 127.0.0.1 (set `MQTT_BIND=0.0.0.0` in `deploy/.env`
while a real Pi connects to the laptop). For live editing:

```bash
(cd middleware/iam && mvn -q package) && (cd middleware/api && mvn -q package)
export MSYS_NO_PATHCONV=1                                  # Git Bash only
docker compose -f deploy/compose.yaml -f deploy/compose.dev.yaml --profile demo up -d --build
bash deploy/wait_ready.sh
python deploy/hosting_smoke_test.py                        # hosts, HTTPS, CORS and both sign-ins
python deploy/smoke_test.py                                # full demo path (the simulator runs in the demo profile)
```

Both tests trust `deploy/certs/basilcare.crt` (copied by `start.sh`) and need the four names in the hosts
file. If a local MongoDB already uses port 27017, set `MONGO_PORT=27018`. After changing Java code, rebuild
the WAR and run `docker compose -f deploy/compose.yaml restart wildfly`.

Expected end of the smoke test:

```
[ok] pump command executed by the device and audited (state now on)
[ok] unsafe pump command rejected by the safety policy and audited (duration_too_long)
[ok] pump stopped

SMOKE TEST PASSED
```

## Broker persistence

Mosquitto keeps sessions and queued messages on disk (laptop: `mosquitto/mosquitto.conf`; server: Ubuntu's
default). Without it, a broker restart forgets Node-RED's persistent session, and the readings a Pi sends right
after the restart (its offline backlog) are dropped: the edge outage test measured 8 lost readings without
persistence and none with it.
