#!/usr/bin/env python3
"""Download a model from Hugging Face or ModelScope into the app cache."""

from __future__ import annotations

import json
import sys
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path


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


def download_hugging_face(model_id: str, destination: Path) -> Path:
    from huggingface_hub import snapshot_download

    return Path(
        snapshot_download(
            repo_id=model_id,
            local_dir=str(destination),
        )
    )


def estimate_hugging_face_size(model_id: str) -> int | None:
    try:
        from huggingface_hub import snapshot_download

        files = snapshot_download(repo_id=model_id, dry_run=True)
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
    if requested_source == "automatic":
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
    total = estimate_hugging_face_size(model_id) if source == "huggingFace" else None
    stop = threading.Event()
    monitor = threading.Thread(target=monitor_progress, args=(destination, total, stop), daemon=True)
    monitor.start()
    try:
        if source == "modelScope":
            model_path = download_model_scope(model_id, destination)
        elif source == "huggingFace":
            model_path = download_hugging_face(model_id, destination)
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
    (destination / "model-manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(json.dumps({"event": "progress", "percent": 100.0}, ensure_ascii=False), flush=True)
    print(json.dumps({"event": "complete", **manifest}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr, flush=True)
        raise
