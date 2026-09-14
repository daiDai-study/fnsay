#!/usr/bin/env python3
"""Persistent JSON-lines bridge for the native macOS app."""

import contextlib
import json
import os
import sys
import tempfile
import time
import traceback
import wave

os.environ.setdefault("HF_HUB_DISABLE_PROGRESS_BARS", "1")
os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")


def send(payload: dict) -> None:
    print(json.dumps(payload, ensure_ascii=False), flush=True)


def main() -> None:
    backend = os.environ.get("OPEN_TYPELESS_QWEN_BACKEND", "mlx").lower()
    model_id = os.environ.get("OPEN_TYPELESS_QWEN_MODEL", "mlx-community/Qwen3-ASR-1.7B-8bit")

    with contextlib.redirect_stdout(sys.stderr):
        started = time.perf_counter()
        if backend != "mlx":
            raise ValueError(f"不支持的 Qwen ASR 后端：{backend}")
        from mlx_audio.stt.utils import load_model

        model = load_model(model_id)
        device = "mlx-gpu"
        load_seconds = time.perf_counter() - started

        # Warm the first audio inference and Metal kernels with a short silent
        # clip. A failure here should not prevent the real service from starting.
        warmup_started = time.perf_counter()
        try:
            with tempfile.NamedTemporaryFile(suffix=".wav") as audio:
                with wave.open(audio.name, "wb") as wav:
                    wav.setnchannels(1)
                    wav.setsampwidth(2)
                    wav.setframerate(16000)
                    wav.writeframes(b"\x00\x00" * 8000)
                from mlx_audio.stt.generate import generate_transcription

                generate_transcription(
                    model=model,
                    audio=audio.name,
                    output_path="-",
                    format="txt",
                    language="Chinese",
                    verbose=False,
                )
        except Exception:
            traceback.print_exc(file=sys.stderr)
        warmup_seconds = time.perf_counter() - warmup_started

    send({
        "type": "ready",
        "backend": backend,
        "model": model_id,
        "device": device,
        "load_seconds": round(load_seconds, 3),
        "warmup_seconds": round(warmup_seconds, 3),
    })

    for line in sys.stdin:
        try:
            request = json.loads(line)
            if request.get("type") == "shutdown":
                break
            if request.get("type") != "transcribe":
                continue

            request_id = request["id"]
            started = time.perf_counter()
            with contextlib.redirect_stdout(sys.stderr):
                from mlx_audio.stt.generate import generate_transcription

                result = generate_transcription(
                    model=model,
                    audio=request["audio"],
                    output_path="-",
                    format="txt",
                    language=request.get("language") or "Chinese",
                    verbose=False,
                )
            send({
                "type": "result",
                "id": request_id,
                "text": result.text,
                "language": getattr(result, "language", ""),
                "seconds": round(time.perf_counter() - started, 3),
            })
        except Exception as error:
            send({
                "type": "error",
                "id": request.get("id") if "request" in locals() else None,
                "message": str(error),
            })
            traceback.print_exc(file=sys.stderr)


if __name__ == "__main__":
    main()
