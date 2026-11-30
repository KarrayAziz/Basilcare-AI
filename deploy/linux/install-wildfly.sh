#!/usr/bin/env bash
# Installs a WildFly release and makes it the one systemd runs (/opt/wildfly -> /opt/wildfly-<version>).
#   sudo bash install-wildfly.sh [VERSION | latest]      (default: latest, see deploy/wildfly/latest-version.sh)
#
# Used by install.sh (first installation) and by deploy.sh when the pipeline finds a newer release.
# - The archive is checked against the SHA-1 published with the release on GitHub.
# - The new release is unpacked next to the current one; the previous one is kept for a rollback
#   (install-wildfly.sh <previous version>), older ones are deleted.
# - Nothing is copied from the old standalone.xml: deploy.sh applies the course's host scripts again
#   after an upgrade, so the whole configuration comes from Git.
# WildFly must be stopped first (deploy.sh does it).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
VERSION=${1:-latest}
[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo bash $0" >&2; exit 1; }
if [ "$VERSION" = latest ]; then
    VERSION=$(bash "$HERE/../wildfly/latest-version.sh")
fi
case "$VERSION" in
    [0-9]*.Final) ;;
    *) echo "Not a final WildFly release: '$VERSION'" >&2; exit 2 ;;
esac
TARGET=/opt/wildfly-$VERSION
LINK=/opt/wildfly
if [ -e "$LINK" ] && [ ! -L "$LINK" ]; then
    echo "$LINK is a directory, not a link: move it away before using this script" >&2
    exit 1
fi

id wildfly >/dev/null 2>&1 || useradd --system --home-dir "$LINK" --shell /usr/sbin/nologin wildfly

if [ ! -f "$TARGET/jboss-modules.jar" ]; then
    echo "== downloading WildFly $VERSION"
    url="https://github.com/wildfly/wildfly/releases/download/$VERSION/wildfly-$VERSION.tar.gz"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL --retry 3 -o "$tmp/wildfly.tar.gz" "$url"
    expected=$(curl -fsSL --retry 3 "$url.sha1" | cut -c1-40)
    echo "$expected  $tmp/wildfly.tar.gz" | sha1sum --check --quiet - \
        || { echo "WildFly $VERSION: checksum mismatch, nothing installed" >&2; exit 1; }
    rm -rf "$TARGET.partial"
    mkdir -p "$TARGET.partial"
    tar xzf "$tmp/wildfly.tar.gz" -C "$TARGET.partial" --strip-components=1
    mv "$TARGET.partial" "$TARGET"
fi
chown -R wildfly:wildfly "$TARGET"

previous=$(readlink "$LINK" 2>/dev/null || true)
ln -sfn "$TARGET" "$LINK.new"
mv -T "$LINK.new" "$LINK"            # atomic switch of the link
for old in /opt/wildfly-[0-9]*; do   # keep the new release and the one it replaces
    [ -d "$old" ] || continue
    [ "$old" = "$TARGET" ] || [ "$old" = "$previous" ] || rm -rf "$old"
done

install -m 644 "$HERE/wildfly.service" /etc/systemd/system/wildfly.service
systemctl daemon-reload
systemctl enable wildfly >/dev/null 2>&1
echo "WildFly $VERSION installed in $TARGET (${previous:+previous: $previous, }$LINK points to it)"
