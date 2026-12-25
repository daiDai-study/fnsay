#!/bin/sh
set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_CONFIG=${1:-debug}
APP_DIR="$PROJECT_DIR/build/FnSay.app"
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
chmod 755 "$app_binary"
mv "$app_binary" "$APP_DIR/Contents/MacOS/FnSay"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$PROJECT_DIR/runtime/qwen_asr_server.py" "$APP_DIR/Contents/Resources/qwen_asr_server.py"
cp "$PROJECT_DIR/runtime/spark_llm_server.py" "$APP_DIR/Contents/Resources/spark_llm_server.py"
cp "$PROJECT_DIR/runtime/spokenly_cleanup_server.py" "$APP_DIR/Contents/Resources/spokenly_cleanup_server.py"
cp "$PROJECT_DIR/runtime/download_model.py" "$APP_DIR/Contents/Resources/download_model.py"

if [ "${BUNDLE_RUNTIMES:-0}" = "1" ]; then
    RUNTIME_DIR="$APP_DIR/Contents/Resources/Runtimes"
    rm -rf "$RUNTIME_DIR"
    mkdir -p "$RUNTIME_DIR"
    PYTHON_BIN=$(realpath "$PROJECT_DIR/.venv-qwen-mlx/bin/python")
    PYTHON_ROOT=$(CDPATH= cd -- "$(dirname "$PYTHON_BIN")/.." && pwd)
    cp -R "$PYTHON_ROOT" "$RUNTIME_DIR/Python"
    cp -RL "$PROJECT_DIR/.venv-qwen-mlx" "$RUNTIME_DIR/.venv-qwen-mlx"
    cp -RL "$PROJECT_DIR/.venv-spark" "$RUNTIME_DIR/.venv-spark"
    cp -R "$PROJECT_DIR/runtime/Spark-MLX-LLM" "$RUNTIME_DIR/Spark-MLX-LLM"
    rm -rf "$RUNTIME_DIR/Spark-MLX-LLM/.git" "$RUNTIME_DIR/Spark-MLX-LLM/tests"
    find "$RUNTIME_DIR" -type d -name __pycache__ -prune -exec rm -rf {} +
fi
codesign --force --deep --sign - \
    --identifier "io.github.daidai-study.fnsay" \
    --requirements "$PROJECT_DIR/Resources/FnSay.requirements" \
    "$APP_DIR"

echo "$APP_DIR"
