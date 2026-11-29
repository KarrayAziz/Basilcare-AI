#!/usr/bin/env bash
# Prints the latest final WildFly release, e.g. 42.0.0.Final.
# Source: the "latest release" of github.com/wildfly/wildfly (betas are pre-releases, never "latest").
# Used by the pipeline (.github/workflows) and by the server's install and upgrade (deploy/linux).
#   bash deploy/wildfly/latest-version.sh
# GITHUB_TOKEN, if set, avoids GitHub's anonymous limit (60 requests per hour per address).
set -euo pipefail

auth=()
[ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
tag=$(curl -fsSL --retry 3 ${auth[@]+"${auth[@]}"} -H "Accept: application/vnd.github+json" \
        https://api.github.com/repos/wildfly/wildfly/releases/latest \
    | sed -n 's/^ *"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)

case "$tag" in
    [0-9]*.Final) echo "$tag" ;;
    *) echo "Unexpected latest WildFly release tag: '$tag'" >&2; exit 1 ;;
esac
