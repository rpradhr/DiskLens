#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DiskLens"
VERSION="1.4.0"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
DMG_PATH="$DIST_DIR/${DMG_NAME}"
SHA_PATH="${DMG_PATH}.sha256"

SKIP_BUILD=0
if [ "${1:-}" = "--skip-build" ]; then
  SKIP_BUILD=1
fi

if [ "$SKIP_BUILD" -eq 0 ] || [ ! -d "$APP_BUNDLE" ]; then
  bash "$ROOT_DIR/scripts/build-app.sh"
fi

STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGING_DIR"' EXIT

echo "1. Staging ${APP_NAME}.app and Applications symlink..."
cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "2. Creating compressed DMG at $DMG_PATH..."
rm -f "$DMG_PATH" "$SHA_PATH"
hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "3. Verifying DMG and computing SHA-256..."
hdiutil verify "$DMG_PATH"
(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")

DMG_SIZE=$(du -h "$DMG_PATH" | awk '{print $1}')
SHA_VAL=$(awk '{print $1}' "$SHA_PATH")
echo "Built DMG: $DMG_PATH ($DMG_SIZE)"
echo "SHA-256:   $SHA_VAL"
