"""Time a local JSON-lines worker. Never fetch weights or send audio over the network."""

import argparse
from contextlib import contextmanager, ExitStack
import json
import os
from pathlib import Path
from statistics import median
import subprocess
import sys
from time import perf_counter, sleep


ROOT = Path(__file__).resolve().parents[1]


@contextmanager
def start_worker(python, worker, env):
    start = perf_counter()
    with subprocess.Popen([str(python), "-B", str(worker)], env=env, text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            ready = json.loads(proc.stdout.readline())
            assert ready["type"] == "ready", ready
            print(f"{worker.name} ready {perf_counter() - start:.3f}s (load {ready['load_seconds']}s, warmup {ready['warmup_seconds']}s)", flush=True)
            yield proc, ready
        finally:
            proc.stdin.close()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.terminate()


def run():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", type=Path, help="Existing local model directory")
    parser.add_argument("--engine", choices=["qwen", "sensevoice", "whisper", "nemotron", "cohere", "phonon2", "tinyasr", "spark", "spokenly"], default="qwen")
    parser.add_argument("--english", type=Path, help="Path to an English WAV sample")
    parser.add_argument("--english-only", action="store_true", help="Skip Mandarin and mixed samples")
    parser.add_argument("--sample", type=Path, help="Use a single WAV sample in any supported language")
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--idle", type=float, default=0, help="Cohere: idle seconds before each paired test")
    parser.add_argument("--recording", type=float, default=4, help="Simulated capture duration for --idle")
    parser.add_argument("--cleanup-model", type=Path, help="For --idle: also run Spokenly on each transcript")
    parser.add_argument("--cleanup-python", type=Path, default=ROOT / ".venv-spark/bin/python")
    parser.add_argument("--audio", type=Path, default=ROOT / "benchmarks/audio")
    parser.add_argument("--worker", type=Path)
    args = parser.parse_args()
    if args.rounds < 1 or not args.model.is_dir():
        parser.error("Specify a local model directory and at least one round")
    if args.idle and (args.engine != "cohere" or args.idle < 10 or args.recording <= 0):
        parser.error("--idle requires Cohere, >=10 idle seconds and a positive recording duration")
    if args.sample and (args.english or args.english_only or args.engine in ("spark", "spokenly")):
        parser.error("--sample replaces all other ASR sample options")
    if args.cleanup_model and not (args.idle and args.cleanup_model.is_dir() and args.cleanup_python.is_file()):
        parser.error("--cleanup-model requires --idle, a local Spokenly model and its Python runtime")
    if args.engine in ("spark", "spokenly"):
        samples = {
            "mandarin": "嗯，我觉得我们可以先做一个简单的版本，然后呢，重点优化中文和英文的识别速度，最后再把杂乱的想法整理成清晰的文字。",
            "mixed": "请用SwiftUI调整FnSay的界面,然后在Mac上跑一遍Benchmark。",
            "english": "um could you could you send the updated API docs to the design team before lunch",
            "correction": "我们把会议改到周三，不对，周四下午三点半，记得通知产品和设计团队。",
        }
        cases = {key: {"type": "rewrite", "text": text} for key, text in samples.items()}
    else:
        cases = {}
        samples = {} if args.english_only or args.engine == "phonon2" else {
            k: args.audio / f"{k}.wav" for k in ("mandarin", "mixed")
        }
        samples["english"] = args.english or args.audio / "english.wav"
        if args.sample:
            samples = {args.sample.stem: args.sample}
        for name, audio in samples.items():
            if not audio.is_file():
                parser.error(f"Missing test fixture: {audio}")
            cases[name] = {"type": "transcribe", "audio": str(audio.resolve())}
    script, model_var = {
        "spark": ("spark_llm_server.py", "FNSAY_SPARK_MODEL"),
        "spokenly": ("spokenly_cleanup_server.py", "FNSAY_SPOKENLY_MODEL"),
    }.get(args.engine, ("qwen_asr_server.py", "FNSAY_QWEN_MODEL"))
    worker = args.worker or ROOT / "runtime" / script
    env = dict(os.environ, HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", FNSAY_ASR_ENGINE=args.engine)
    env[model_var] = str(args.model.resolve())
    with ExitStack() as stack:
        cleanup = None
        if args.cleanup_model:
            text_env = dict(env, FNSAY_SPOKENLY_MODEL=str(args.cleanup_model.resolve()))
            cleanup, _ = stack.enter_context(start_worker(
                args.cleanup_python, worker.with_name("spokenly_cleanup_server.py"), text_env
            ))
        with start_worker(sys.executable, worker, env) as (proc, ready):
            durations = {key: [] for key in cases}
            if args.idle:
                assert ready.get("recording_prefetch")
                durations = {f"{key}/{mode}": [] for key in cases for mode in ("baseline", "prefetch")}
                if cleanup:
                    durations.update({f"{name}/{step}": [] for name in durations for step in ("cleanup", "total")})
            texts = {}
            for i in range(args.rounds):
                modes = ("baseline", "prefetch") if args.idle else (None,)
                for key, mode in ((k, m) for k in cases for m in (modes[::-1] if i % 2 else modes)):
                    name = f"{key}/{mode}" if mode else key
                    case = cases[key]
                    uid = f"{name}-{i}"
                    if mode:
                        sleep(args.idle)
                        if mode == "prefetch":
                            print(json.dumps({"type": "recording", "active": True}), file=proc.stdin, flush=True)
                        sleep(args.recording)
                    start = perf_counter()
                    if mode == "prefetch":
                        print(json.dumps({"type": "recording", "active": False}), file=proc.stdin, flush=True)
                    print(json.dumps({**case, "id": uid}), file=proc.stdin, flush=True)
                    result = json.loads(proc.stdout.readline())
                    elapsed = perf_counter() - start
                    if result.get("id") != uid or result["type"] != "result":
                        raise RuntimeError("Unexpected worker response")
                    durations[name].append(round(elapsed, 3))
                    if cleanup:
                        rewrite = {"type": "rewrite", "id": uid, "text": result["text"]}
                        print(json.dumps(rewrite), file=cleanup.stdin, flush=True)
                        cleaned = json.loads(cleanup.stdout.readline())
                        total = perf_counter() - start
                        if cleaned.get("id") != uid or cleaned["type"] != "result":
                            raise RuntimeError("Unexpected cleanup response")
                        durations[f"{name}/cleanup"].append(round(total - elapsed, 3))
                        durations[f"{name}/total"].append(round(total, 3))
                    if mode:
                        status = result.get("prefetch", "unknown")
                        if "prefetch_percent" in result:
                            status += f" ({result['prefetch_percent']}% in {result['prefetch_seconds']}s)"
                        print(name, "after idle", round(elapsed, 3), "s",
                              "prefetch:", status,
                              "audio:", result.get("audio_seconds"), flush=True)
                        if key in texts and texts[key] != result["text"]:
                            raise RuntimeError("Transcript changed during idle benchmark")
                        texts[key] = result["text"]
                        continue
                    if result["text"] != texts.get(name):
                        texts[name] = result["text"]
                        print(name, texts[name], flush=True)
            for name, times in durations.items():
                print(f"{name}: {times} median={median(times):.3f}s")


if __name__ == "__main__":
    run()
