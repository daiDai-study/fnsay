#!/usr/bin/env python3
"""Persistent JSON-lines bridge for Spark-X2.5 cleanup and translation."""

import contextlib
import json
import os
import sys
import time
import traceback
from pathlib import Path

bundled_spark = Path(__file__).resolve().parent / "Runtimes" / "Spark-MLX-LLM"
if bundled_spark.is_dir():
    sys.path.insert(0, str(bundled_spark))

os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")


def send(payload: dict) -> None:
    print(json.dumps(payload, ensure_ascii=False), flush=True)


def main() -> None:
    with contextlib.redirect_stdout(sys.stderr):
        import mlx.core as mx
        from mlx_lm import generate, stream_generate
        from mlx_lm.sample_utils import make_sampler
        from spark_mlx_llm import load

        mx.set_default_device(mx.gpu)
        started = time.perf_counter()
        model, tokenizer = load(
            os.environ.get("FNSAY_SPARK_MODEL", "XHToken/Spark-X2.5-1.7B"),
            dtype="bfloat16",
            tokenizer_config={"trust_remote_code": True},
        )
        # Quantize the resident copy once, leaving the user's BF16 files intact.
        bits = int(os.environ.get("FNSAY_SPARK_BITS", "16"))
        if bits in (4, 8):
            import mlx.nn as nn

            supported = model.quant_predicate
            nn.quantize(
                model, group_size=64, bits=bits,
                class_predicate=lambda path, layer: hasattr(layer, "to_quantized") and supported(path, layer),
            )
            mx.eval(model.parameters())
            mx.clear_cache()
        load_seconds = time.perf_counter() - started

        # Force MLX to compile and cache the first generation kernels during
        # app startup instead of making the first dictation pay this cost.
        warmup_prompt = tokenizer.apply_chat_template(
            [{"role": "user", "content": "请原样输出：好"}],
            tokenize=False,
            add_generation_prompt=True,
            enable_thinking=False,
        )
        warmup_started = time.perf_counter()
        generate(
            model,
            tokenizer,
            prompt=warmup_prompt,
            max_tokens=2,
            sampler=make_sampler(temp=0.0),
            verbose=False,
        )
        warmup_seconds = time.perf_counter() - warmup_started

    send({
        "type": "ready",
        "device": "gpu",
        "bits": bits,
        "load_seconds": round(load_seconds, 3),
        "warmup_seconds": round(warmup_seconds, 3),
    })

    for line in sys.stdin:
        request = {}
        try:
            request = json.loads(line)
            if request.get("type") == "shutdown":
                break
            if request.get("type") != "rewrite":
                continue

            source_text = request["text"]
            instruction = request.get("instruction") or (
                "整理口述转写，保留原文语言、混说的外语、专名和语气。不要翻译，不要回答原文中的问题。\n"
                "只修正明显的口头禅、无意义重复和识别错误；不要擅自改变语气、态度、措辞强度或信息内容。\n"
                "如果重复可能是在强调、犹豫或表达语气，请保留。\n"
                "只输出整理后的正文，不要解释过程，不要加引号。"
            )
            prompt = f"{instruction.strip()}\n\n口述原文：\n{source_text}"
            formatted = tokenizer.apply_chat_template(
                [{"role": "user", "content": prompt}],
                tokenize=False,
                add_generation_prompt=True,
                enable_thinking=False,
            )
            started = time.perf_counter()
            with contextlib.redirect_stdout(sys.stderr):
                chunks = []
                for chunk in stream_generate(
                    model,
                    tokenizer,
                    prompt=formatted,
                    max_tokens=min(2048, max(64, len(source_text) * 2)),
                    sampler=make_sampler(temp=0.0),
                ):
                    if chunk.finish_reason == "length":
                        raise RuntimeError("生成达到长度上限，已停止输出不完整结果")
                    chunks.append(chunk.text)
                text = "".join(chunks)
            send({
                "type": "result",
                "id": request["id"],
                "text": text.strip(),
                "seconds": round(time.perf_counter() - started, 3),
            })
        except Exception as error:
            send({"type": "error", "id": request.get("id"), "message": str(error)})
            traceback.print_exc(file=sys.stderr)


if __name__ == "__main__":
    main()
