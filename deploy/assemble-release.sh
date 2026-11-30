#!/usr/bin/env bash
# Assembles what deploy/linux/deploy.sh installs on the server, after both WARs are built.
# Used by .github/workflows/deploy.yml and hosting-ci.yml, so CI tests exactly what is deployed.
#   bash deploy/assemble-release.sh <directory>      (relative to the repository root)
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=${1:-}
case "$OUT" in
    ""|/|.|..|*/..|../*) echo "usage: assemble-release.sh <new directory>" >&2; exit 2 ;;
esac
for war in middleware/iam/target/iam-1.0.war middleware/api/target/api-1.0.war; do
    [ -f "$war" ] || { echo "Missing $war: build it first (mvn package)" >&2; exit 1; }
done

rm -rf "$OUT"
mkdir -p "$OUT/frontends" "$OUT/node-red" "$OUT/deploy"
cp middleware/iam/target/iam-1.0.war middleware/api/target/api-1.0.war "$OUT/"
# Only the files the browser needs: no tests, no README.
cp -r frontends/frontoffice "$OUT/frontends/farmer"
cp -r frontends/backoffice "$OUT/frontends/admin"
rm -rf "$OUT"/frontends/*/test "$OUT"/frontends/*/README.md
cp iot/node-red/flows.json iot/node-red/settings.js "$OUT/node-red/"
# The farmer assistant's runtime: its package and corpus (no tests, evaluations or caches).
mkdir -p "$OUT/assistant"
cp -r iot/ai/service/basilcare_assistant iot/ai/service/corpus "$OUT/assistant/"
find "$OUT/assistant" -name __pycache__ -type d -prune -exec rm -rf {} +
cp -r deploy/wildfly deploy/linux "$OUT/deploy/"
echo "Release assembled in $OUT"
