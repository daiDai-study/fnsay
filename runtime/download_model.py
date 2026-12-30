#!/usr/bin/env python3
"""Download a model from Hugging Face or ModelScope into the app cache."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SPOKENLY_ID = "cserb/Spokenly-Cleanup-1-MLX-8bit"
SPOKENLY_REVISION = "0a81afa8a4ba33f4621a8206ec49e7c1b6ef1068"
SPOKENLY_SHA256 = "fcc65b020f51c84e2133945300f8d8b76928f2f67f35f5607661e27c7d5f25be"
TINYASR_ID = "TelegramMessenger/TinyASR"
# tinyasr-kit 0.1.0 pins the HF revision and verifies each gzip before publishing
# it. Also verify the extracted files, including any reused after cancellation.
TINYASR_REVISION = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"
TINYASR_FILES = {
    "zh.tzf": "77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd",
    "en-ru-uk.tzf": "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69",
    "tinylid.bin": "fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc",
    "silero_vad.onnx": "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31",
}


def download_tinyasr(destination: Path) -> Path:
    from tinyasr_kit.models import fetch_model

    # The repository also contains several GB of training checkpoints. Never
    # snapshot it, even for a dry run. fetch_model only fetches models/<name>.gz.
    root = destination / "models"
    directory = root / TINYASR_REVISION[:12]
    directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root) as staging:
        for name, expected in TINYASR_FILES.items():
            path = directory / name
            if path.is_file():
                with path.open("rb") as cached:
                    if hashlib.file_digest(cached, "sha256").hexdigest() == expected:
                        continue
            downloaded = fetch_model(name, Path(staging))
            if downloaded.parent.name != directory.name:
                raise RuntimeError("TinyASR 运行库与模型版本不匹配")
            with downloaded.open("rb") as weights:
                if hashlib.file_digest(weights, "sha256").hexdigest() != expected:
                    raise RuntimeError(f"TinyASR 校验失败：{name}，请重新下载")
            downloaded.replace(path)
    return directory


def probe_latency(url: str, attempts: int = 3) -> tuple[bool, float]:
    samples = []
    for _ in range(attempts):
        started = time.perf_counter()
        try:
            request = urllib.request.Request(url, method="HEAD")
            with urllib.request.urlopen(request, timeout=4) as response:
                if response.status < 500:
                    samples.append(time.perf_counter() - started)
        except (OSError, urllib.error.URLError, TimeoutError):
            continue
    if not samples:
        return False, float("inf")
    samples.sort()
    return True, samples[len(samples) // 2]


def has_modelscope() -> bool:
    try:
        import modelscope  # noqa: F401
        return True
    except ImportError:
        return False


def choose_source(hf_model_id: str, modelscope_model_id: str) -> tuple[str, float, float]:
    ms_available = has_modelscope()
    with ThreadPoolExecutor(max_workers=2) as executor:
        hf_probe = executor.submit(
            probe_latency,
            f"https://huggingface.co/{hf_model_id}/resolve/main/config.json",
        )
        ms_probe = (
            executor.submit(
                probe_latency,
                f"https://modelscope.cn/api/v1/models/{modelscope_model_id}",
            )
            if ms_available
            else None
        )
        hf_ok, hf_time = hf_probe.result()
        ms_ok, ms_time = ms_probe.result() if ms_probe else (False, float("inf"))

    if ms_ok and (not hf_ok or ms_time < hf_time):
        return "modelScope", hf_time, ms_time
    if hf_ok:
        return "huggingFace", hf_time, ms_time
    if ms_available and ms_ok:
        return "modelScope", hf_time, ms_time
    raise RuntimeError("Hugging Face 和 ModelScope 当前都无法连接")


def download_hugging_face(model_id: str, destination: Path, revision: str | None = None) -> Path:
    from huggingface_hub import snapshot_download

    return Path(
        snapshot_download(
            repo_id=model_id,
            revision=revision,
            local_dir=str(destination),
        )
    )


def estimate_hugging_face_size(model_id: str, revision: str | None = None) -> int | None:
    try:
        from huggingface_hub import snapshot_download

        files = snapshot_download(repo_id=model_id, revision=revision, dry_run=True)
        total = sum(int(getattr(item, "file_size", 0) or 0) for item in files)
        return total or None
    except Exception:
        return None


def directory_size(directory: Path) -> int:
    total = 0
    for path in directory.rglob("*"):
        try:
            if path.is_file():
                total += path.stat().st_size
        except OSError:
            continue
    return total


def monitor_progress(destination: Path, total: int | None, stop: threading.Event) -> None:
    previous_size = directory_size(destination)
    previous_time = time.perf_counter()
    while not stop.wait(0.5):
        now = time.perf_counter()
        current_size = directory_size(destination)
        interval = max(0.1, now - previous_time)
        speed = max(0.0, (current_size - previous_size) / interval)
        previous_size = current_size
        previous_time = now
        payload = {
            "event": "progress",
            "bytes": current_size,
            "speed": round(speed, 1),
        }
        if total:
            payload["percent"] = round(min(99.0, current_size / total * 100), 1)
        print(json.dumps(payload, ensure_ascii=False), flush=True)


def download_model_scope(model_id: str, destination: Path) -> Path:
    try:
        from modelscope import snapshot_download
    except ImportError as error:
        raise RuntimeError(
            "当前运行环境未安装 ModelScope。请在对应 Python 环境执行：uv pip install modelscope"
        ) from error

    return Path(snapshot_download(model_id=model_id, cache_dir=str(destination)))


def main() -> None:
    if len(sys.argv) != 6:
        raise SystemExit("usage: download_model.py HF_MODEL_ID MODELSCOPE_MODEL_ID SOURCE DESTINATION DESCRIPTOR")

    hf_model_id, modelscope_model_id, requested_source, destination_arg, descriptor = sys.argv[1:]
    destination = Path(destination_arg).expanduser().resolve()
    destination.mkdir(parents=True, exist_ok=True)
    hf_latency = ms_latency = float("inf")
    revision = {SPOKENLY_ID: SPOKENLY_REVISION, TINYASR_ID: TINYASR_REVISION}.get(hf_model_id)
    if revision:
        # Pinned, verified models are only supported from Hugging Face.
        source = "huggingFace"
    elif requested_source == "automatic":
        source, hf_latency, ms_latency = choose_source(hf_model_id, modelscope_model_id)
    else:
        source = requested_source

    selection = {"event": "start", "source": source}
    if hf_latency != float("inf"):
        selection["huggingFaceLatencyMs"] = round(hf_latency * 1000)
    if ms_latency != float("inf"):
        selection["modelScopeLatencyMs"] = round(ms_latency * 1000)
    print(json.dumps(selection, ensure_ascii=False), flush=True)
    model_id = modelscope_model_id if source == "modelScope" else hf_model_id
    if model_id == TINYASR_ID:
        total = 94_757_309  # monitor_progress measures extracted bytes, not gzip bytes.
    else:
        total = estimate_hugging_face_size(model_id, revision) if source == "huggingFace" else None
    stop = threading.Event()
    monitor = threading.Thread(target=monitor_progress, args=(destination, total, stop), daemon=True)
    monitor.start()
    try:
        if model_id == TINYASR_ID:
            model_path = download_tinyasr(destination)
        elif source == "modelScope":
            model_path = download_model_scope(model_id, destination)
        elif source == "huggingFace":
            model_path = download_hugging_face(model_id, destination, revision)
            if model_id == SPOKENLY_ID:
                with (model_path / "model.safetensors").open("rb") as weights:
                    if hashlib.file_digest(weights, "sha256").hexdigest() != SPOKENLY_SHA256:
                        raise RuntimeError("Spokenly 权重校验失败，请重新下载")
        else:
            raise RuntimeError(f"未知下载来源：{source}")
    finally:
        stop.set()
        monitor.join(timeout=1)

    model_path = model_path.expanduser().resolve()
    if not model_path.is_dir():
        raise RuntimeError(f"模型下载完成，但找不到模型目录：{model_path}")
    manifest = {
        "modelID": hf_model_id,
        "sourceModelID": model_id,
        "source": source,
        "path": str(model_path),
        "descriptor": descriptor,
    }
    if revision:
        manifest["revision"] = revision
    (destination / "model-manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    (destination / ".fnsay-partial").unlink(missing_ok=True)
    print(json.dumps({"event": "progress", "percent": 100.0}, ensure_ascii=False), flush=True)
    print(json.dumps({"event": "complete", **manifest}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr, flush=True)
        raise
