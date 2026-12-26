#!/bin/sh
set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_CONFIG=${1:-debug}
APP_DIR="${FNSAY_BUILD_DIR:-$PROJECT_DIR/build}/FnSay.app"
export CLANG_MODULE_CACHE_PATH="$PROJECT_DIR/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT_DIR/.build/module-cache"

. "$PROJECT_DIR/scripts/select-sdk.sh"

cd "$PROJECT_DIR"
swift build --sdk "$SDKROOT" -c "$BUILD_CONFIG"

BIN_DIR=$(swift build --sdk "$SDKROOT" -c "$BUILD_CONFIG" --show-bin-path)
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
# Replace the executable atomically: a running copy may still be using the old
# signed image until the user has finished editing their last dictation.
app_binary=$(mktemp "$APP_DIR/Contents/MacOS/FnSay.XXXXXX")
cp "$BIN_DIR/FnSay" "$app_binary"
if [ "$BUILD_CONFIG" = release ]; then
    strip -S "$app_binary"
fi
chmod 755 "$app_binary"
mv "$app_binary" "$APP_DIR/Contents/MacOS/FnSay"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP_DIR/Contents/Resources/"
cp "$PROJECT_DIR/runtime/qwen_asr_server.py" "$APP_DIR/Contents/Resources/qwen_asr_server.py"
cp "$PROJECT_DIR/runtime/spark_llm_server.py" "$APP_DIR/Contents/Resources/spark_llm_server.py"
cp "$PROJECT_DIR/runtime/spokenly_cleanup_server.py" "$APP_DIR/Contents/Resources/spokenly_cleanup_server.py"
cp "$PROJECT_DIR/runtime/download_model.py" "$APP_DIR/Contents/Resources/download_model.py"

if [ "${BUNDLE_RUNTIMES:-0}" = "1" ]; then
    sh scripts/bundle-runtimes.sh "$APP_DIR/Contents/Resources/Runtimes"
fi
if [ -d "$APP_DIR/Contents/Resources/Runtimes" ]; then
    plutil -replace LSMinimumSystemVersion -string 15.0 "$APP_DIR/Contents/Info.plist"
fi
codesign --force --deep --sign - \
    --identifier "io.github.daidai-study.fnsay" \
    --requirements "$PROJECT_DIR/Resources/FnSay.requirements" \
    "$APP_DIR"

echo "$APP_DIR"
