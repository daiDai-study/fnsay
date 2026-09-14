#!/bin/sh
set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP_DIR="$PROJECT_DIR/build/Open Typeless.app"
STAGING_DIR="$PROJECT_DIR/build/Open Typeless DMG"
DMG_PATH="$PROJECT_DIR/build/Open-Typeless.dmg"

cd "$PROJECT_DIR"
BUNDLE_RUNTIMES=1 "$PROJECT_DIR/scripts/build-app.sh" release
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$APP_DIR" "$STAGING_DIR/Open Typeless.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create -volname "Open Typeless" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
echo "$DMG_PATH"
