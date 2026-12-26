#!/bin/sh
set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DMG_PATH="$PROJECT_DIR/build/FnSay.dmg"

cd "$PROJECT_DIR"
mkdir -p build
STAGING_DIR=$(mktemp -d "$PROJECT_DIR/build/release.XXXXXXXX")
trap 'rm -rf "$STAGING_DIR"' EXIT
FNSAY_BUILD_DIR="$STAGING_DIR" BUNDLE_RUNTIMES=1 ./scripts/build-app.sh release
codesign --verify --deep --strict "$STAGING_DIR/FnSay.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create -volname "FnSay" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
hdiutil verify "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
echo "$DMG_PATH"
