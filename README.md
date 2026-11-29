# BasilCare AI

An intelligent Cloud of Things platform for a small hydroponic sweet-basil farm. Cloud of Things project, SUP'COM 2026-2027: Leith Ben Mabrouk, Aziz Karray, Amir Triki. The scope is in [`docs/BasilCare_Scope_Statement.pdf`](docs/BasilCare_Scope_Statement.pdf).

```
Raspberry Pi 4 (iot/edge/)                        Cloud (deploy/compose.yaml)                         Phones
sensors ─► gateway ─► SQLite queue ─► MQTT ─► Mosquitto ─► Node-RED ─► Jakarta EE API ─► MongoDB
camera ─► quality + TFLite model ─┘            (persistence)  (contract   (WildFly 42)        ▲
pump relay ◄─ local safety rules ◄─ pump/cmd ◄──────────────── checks)    │  ▲ IAM (OAuth+PKCE)
                                                                          └──┴── Farmer PWA, Admin PWA
```

## Repository

The application is organised into three areas:

```text
middleware/             server applications
  core/                 reserved for shared code (no implementation yet)
  api/                  REST API
  iam/                  accounts and login
frontends/
  frontoffice/          Farmer PWA, served at farmer.basilcare.test/
  backoffice/           Admin PWA, served at admin.basilcare.test/
iot/
  node-red/             MQTT ingestion flows
  edge/                 Raspberry Pi gateway
  simulator/            simulated gateway
  ai/
    model/              leaf-model training and evaluation
    service/            cited assistant (CLI and Farmer chat)
```

Deployment scripts, documentation and Postman collections remain in `deploy/`, `docs/`
and `postman/`. The team's `ATTRIBUTION.md` stays at the repository root.
Folder moves do not change HTTP addresses, MQTT topics or OAuth client IDs.
See the [migration notes](docs/repository-structure.md) when updating an existing checkout.

| Folder | What | Status |
|---|---|---|
| [`docs/`](docs/README.md) | scope, [MQTT contract](docs/mqtt-contract.md), [design statement draft and UML](docs/design/README.md), [decisions](docs/decisions/), [user stories](docs/user-stories.md) | ✅ |
| [`middleware/iam/`](middleware/iam/README.md) | identity service: registration, OAuth 2.0 authorization code + PKCE, Ed25519 JWTs | ✅ |
| [`middleware/api/`](middleware/api/README.md) | REST API: devices, telemetry, incidents, alert ranges, safe pump control, ingestion | ✅ 41 tests |
| [`iot/node-red/`](iot/node-red/README.md) | ingestion flow: checks every message against the contract, forwards it to the API, retries | ✅ 17 tests |
| [`iot/simulator/`](iot/simulator/README.md) | simulated Pi with fault injection | ✅ 21 tests |
| [`iot/edge/`](iot/edge/README.md) | Raspberry Pi gateway: sensors (simulated or real), offline queue, local pump safety, leaf screening | ✅ 37 tests; real probes not yet tested |
| [`iot/ai/model/`](iot/ai/model/README.md) | leaf-screening model: dataset split, training, int8 export, evaluation | ✅ pipeline; no real dataset yet |
| [`frontends/frontoffice/`](frontends/frontoffice/README.md), [`frontends/backoffice/`](frontends/backoffice/README.md) | installable PWAs: live dashboard, alerts, pump, screening / registry, alert ranges, audit | 🟡 needs a browser check |
| [`deploy/`](deploy/README.md) | WildFly host scripts, server kit (`linux/`: install, configure, deploy, Let's Encrypt), laptop Compose stack, [end-to-end smoke test](deploy/smoke_test.py) | ✅ smoke tests pass on a laptop; 🟡 server kit not yet run on the VM |
| [`postman/`](postman/README.md) | API collection (28 requests, OAuth 2.0 PKCE) | 🟡 not yet run in Postman |
| [`iot/ai/service/`](iot/ai/service/README.md) | cited CLI/Farmer assistant, Ollama/Gemini adapters, traces/evaluation | 🟡 public gardening chat; MCP/live-data tools and full LLMOps remain |

## Quick start (macOS, Linux or Windows; only Docker Desktop needed)

```bash
git clone https://github.com/KarrayAziz/Basilcare-AI.git && cd Basilcare-AI
bash start.sh
```

`start.sh` builds the WildFly image on the latest WildFly release, creates `deploy/.env` with
random secrets, and starts MongoDB, Mosquitto, Node-RED, WildFly and a virtual Raspberry Pi.
As on the server, WildFly serves everything, each part on its own host (the course's
`add-host` configuration, [deploy/wildfly](deploy/wildfly/README.md)), and it is the only
service reachable from the network (ports 80 and 443). On the first run it asks (each needs
your password):

1. to add `127.0.0.1  farmer.basilcare.test admin.basilcare.test api.basilcare.test iam.basilcare.test`
   to the hosts file (`/etc/hosts` on macOS, `C:\Windows\System32\drivers\etc\hosts` on Windows);
2. to trust the self-signed HTTPS certificate (`deploy/certs/basilcare.crt`), so the browser
   shows no warning and the PWAs can be installed and used offline.

Then open:

- Farmer: <https://farmer.basilcare.test/>
- Admin: <https://admin.basilcare.test/>
- API: <https://api.basilcare.test/api/health>, IAM: <https://iam.basilcare.test/jwk>

Sign in as `admin` with the password `start.sh` prints (`ADMIN_PASSWORD` in `deploy/.env`).
`bash stop.sh` stops everything; `bash stop.sh --reset` also deletes the data.

### Developing (JDK 25, Maven, Python 3.11+)

```bash
(cd middleware/iam && mvn -q package) && (cd middleware/api && mvn -q package)
export MSYS_NO_PATHCONV=1                                   # Git Bash only
docker compose -f deploy/compose.yaml -f deploy/compose.dev.yaml up -d --build   # local WARs and frontends, live
python deploy/smoke_test.py --password change-me-now        # end-to-end check, prints SMOKE TEST PASSED
```

The dev override mounts your locally built WARs and the frontend folders, so frontend edits
are live and a Java change needs only `docker compose -f deploy/compose.yaml restart wildfly`.

The signed-in Farmer app includes an **Assistant** page for public basil-care questions. Set `GEMINI_API_KEY` in the ignored `deploy/.env`; `start.sh` generates the internal service credential. See [assistant setup and scope](docs/farmer-assistant.md).

See [WildFly hosting](deploy/wildfly/README.md) for the host scripts, HTTPS and
offline/login isolation.

### Server

WildFly is installed directly on an Ubuntu VM (no Docker), with Let's Encrypt HTTPS, and the
Deploy workflow updates it over SSH; see [deploy](deploy/README.md).

## Tests

| What | Command |
|---|---|
| API | `cd middleware/api && mvn verify` |
| Edge gateway | `cd iot/edge && python -m unittest discover -s tests -t .` |
| Simulator | `cd iot/simulator && python -m unittest` |
| Node-RED and PWAs | `node --test "iot/node-red/test/*.test.js" "frontends/frontoffice/test/*.mjs" "frontends/backoffice/test/*.js"` |
| Whole stack | `python deploy/smoke_test.py` |
| WildFly hosting and both PKCE redirects | `python deploy/hosting_smoke_test.py` |
| Model dataset audit, provenance and quality checks | `python -m unittest discover -s iot/ai/model/tests -v` (install `iot/ai/model/requirements-mlops.txt`) |
| Cited assistant foundation | `python -m unittest discover -s iot/ai/service/tests -v` (standard library only) |

See the [MLOps run guide](iot/ai/model/MLOPS.md) for dataset checks and an explicit training
pipeline around the existing YOLO scripts. Model CI uses artificial fixtures; it does not
train a detector or replace the model on the Pi.

CI runs the first four on every pull request (`.github/workflows/`). The
[hosting CI](.github/workflows/hosting-ci.yml) deploys the application on a fresh Ubuntu runner
with the server's own scripts, first on an older WildFly and then on the latest release (an
automatic upgrade), and checks HTTPS, the four hosts, CORS and both sign-ins; it also runs every
Monday to catch a new WildFly release. [`deploy.yml`](.github/workflows/deploy.yml) tests
everything and deploys to the server, upgrading WildFly when a newer release exists.
