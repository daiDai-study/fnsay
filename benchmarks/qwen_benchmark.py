import argparse
import json
import os
import platform
import time
from pathlib import Path

import psutil
import torch
from qwen_asr import Qwen3ASRModel


def memory_mb() -> float:
    return psutil.Process(os.getpid()).memory_info().rss / 1024 / 1024


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default="Qwen/Qwen3-ASR-1.7B")
    parser.add_argument("--audio-dir", default="benchmarks/audio")
    parser.add_argument("--output", default="benchmarks/results/qwen3-asr-1.7b.json")
    parser.add_argument("--repeats", type=int, default=1)
    args = parser.parse_args()

    if torch.backends.mps.is_available():
        device = "mps"
        dtype = torch.float16
    else:
        device = "cpu"
        dtype = torch.float32

    started = time.perf_counter()
    model = Qwen3ASRModel.from_pretrained(
        args.model,
        dtype=dtype,
        device_map=device,
        max_inference_batch_size=1,
        max_new_tokens=256,
    )
    load_seconds = time.perf_counter() - started

    cases = []
    for audio in sorted(Path(args.audio_dir).glob("*.wav")):
        runs = []
        result = None
        for _ in range(args.repeats):
            started = time.perf_counter()
            result = model.transcribe(audio=str(audio), language=None)[0]
            runs.append(round(time.perf_counter() - started, 3))
        assert result is not None
        elapsed = runs[-1]
        cases.append({
            "file": audio.name,
            "language": result.language,
            "text": result.text,
            "seconds": elapsed,
            "runs_seconds": runs,
        })
        print(f"{audio.name}: {result.language} | {result.text} | {elapsed:.3f}s", flush=True)

    report = {
        "model": args.model,
        "device": device,
        "dtype": str(dtype),
        "python": platform.python_version(),
        "torch": torch.__version__,
        "load_seconds": round(load_seconds, 3),
        "rss_mb": round(memory_mb(), 1),
        "mps_allocated_mb": round(torch.mps.current_allocated_memory() / 1024 / 1024, 1) if device == "mps" else None,
        "cases": cases,
    }
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(report, ensure_ascii=False, indent=2), flush=True)


if __name__ == "__main__":
    main()
