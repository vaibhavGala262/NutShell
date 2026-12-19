#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
PKGROOT="$DIST_DIR/pkgroot"
CONTROL_TEMPLATE="$ROOT_DIR/packaging/deb/control.in"

VERSION="${VERSION:-}"
if [[ -z "$VERSION" ]]; then
  if git -C "$ROOT_DIR" describe --tags --abbrev=0 >/dev/null 2>&1; then
    VERSION="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 | sed 's/^v//')"
  else
    VERSION="0.1.0"
  fi
fi

ARCH="$(dpkg --print-architecture)"

MAINTAINER="${MAINTAINER:-}"
if [[ -z "$MAINTAINER" ]]; then
  NAME="$(git -C "$ROOT_DIR" config user.name || true)"
  EMAIL="$(git -C "$ROOT_DIR" config user.email || true)"
  if [[ -n "$NAME" && -n "$EMAIL" ]]; then
    MAINTAINER="$NAME <$EMAIL>"
  else
    MAINTAINER="Unknown <unknown@example.com>"
  fi
fi

rm -rf "$DIST_DIR"
mkdir -p "$PKGROOT/DEBIAN"

make -C "$ROOT_DIR" release
make -C "$ROOT_DIR" install DESTDIR="$PKGROOT" PREFIX=/usr

sed \
  -e "s/@VERSION@/$VERSION/" \
  -e "s/@ARCH@/$ARCH/" \
  -e "s/@MAINTAINER@/$MAINTAINER/" \
  "$CONTROL_TEMPLATE" > "$PKGROOT/DEBIAN/control"

OUTPUT_DEB="$DIST_DIR/nutshell_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$PKGROOT" "$OUTPUT_DEB" >/dev/null

echo "Built: $OUTPUT_DEB"
