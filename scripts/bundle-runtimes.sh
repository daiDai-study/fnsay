#!/bin/sh
# Run from the repository root. Build from wheels, never from a developer's venv.
set -eu
destination=$1
case "$destination" in
    */FnSay.app/Contents/Resources/Runtimes) ;;
    *) echo "Expected the app's Runtimes directory" >&2; exit 1 ;;
esac
work=$(mktemp -d "$PWD/build/runtime.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
root="$work/Runtimes"
python=$(uv python find --managed-python 3.12.13)
prefix=$(dirname "$(dirname "$python")")
stdlib="$root/Python/lib/python3.12"
mkdir -p "$stdlib"
rsync -a --exclude site-packages --exclude 'config-*' --exclude __pycache__ \
    --exclude test --exclude tests --exclude 'tkinter' --exclude '_tkinter*' \
    "$prefix/lib/python3.12/" "$stdlib/"
# uv's sysconfig data embeds the absolute installation directory.
FNSAY_PREFIX="$prefix" perl -pi -e 's/\Q$ENV{FNSAY_PREFIX}\E/" + __import__("sys").base_prefix + "/g' \
    "$stdlib"/_sysconfigdata_*.py

packages() {
    # Explicit deployment target so newer build hosts don't select macOS 26/27 MLX.
    MACOSX_DEPLOYMENT_TARGET=15.0 uv pip install --python "$python" \
        --python-platform aarch64-apple-darwin --only-binary :all: --no-deps \
        --target "$work/$1" -r "scripts/requirements/$1.txt"
    mkdir -p "$2"
    rsync -a --exclude /bin --exclude /.lock --exclude __pycache__ \
        --exclude tests --exclude direct_url.json "$work/$1/" "$2/"
}
packages common "$stdlib/site-packages"
packages asr "$root/.venv-qwen-mlx/packages"
packages text "$root/.venv-spark/packages"
for worker in .venv-qwen-mlx .venv-spark; do
    mkdir -p "$root/$worker/bin"
    cp -L "$python" "$root/$worker/bin/python"
done
mkdir -p "$root/Spark-MLX-LLM/spark_mlx_llm"
cp runtime/Spark-MLX-LLM/LICENSE "$root/Spark-MLX-LLM/"
cp runtime/Spark-MLX-LLM/spark_mlx_llm/*.py "$root/Spark-MLX-LLM/spark_mlx_llm/"
mkdir -p "$destination"
rsync -a --delete "$root/" "$destination/"
