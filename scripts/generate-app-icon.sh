#!/bin/sh
set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE="$PROJECT_DIR/Resources/AppIcon.svg"
MASTER="$PROJECT_DIR/Resources/AppIcon-1024.png"
ICONSET="$PROJECT_DIR/Resources/AppIcon.iconset"
OUTPUT="$PROJECT_DIR/Resources/AppIcon.icns"
PREVIEW_DIR="${TMPDIR:-/tmp}/open-typeless-icon-preview"

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
rm -rf "$PREVIEW_DIR"
mkdir -p "$PREVIEW_DIR"
qlmanage -t -s 1024 -o "$PREVIEW_DIR" "$SOURCE" >/dev/null
cp "$PREVIEW_DIR/AppIcon.svg.png" "$MASTER"

make_icon() {
    pixels=$1
    filename=$2
    sips -z "$pixels" "$pixels" "$MASTER" --out "$ICONSET/$filename" >/dev/null
}

make_icon 16 icon_16x16.png
make_icon 32 icon_16x16@2x.png
make_icon 32 icon_32x32.png
make_icon 64 icon_32x32@2x.png
make_icon 128 icon_128x128.png
make_icon 256 icon_128x128@2x.png
make_icon 256 icon_256x256.png
make_icon 512 icon_256x256@2x.png
make_icon 512 icon_512x512.png
cp "$MASTER" "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o "$OUTPUT"
echo "$OUTPUT"
