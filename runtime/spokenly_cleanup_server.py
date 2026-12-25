#!/usr/bin/env python3
"""Local Spokenly Cleanup 1 worker. Only the model chooses output tokens."""

import contextlib
import json
import os
import re
import sys
import time

os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")

import mlx.core as mx
import mlx.nn as nn
from mlx_lm import load, stream_generate
from mlx_lm.models.cache import can_trim_prompt_cache, make_prompt_cache, trim_prompt_cache
from mlx_lm.utils import dequantize_model


def load_model(path):
    model, tokenizer = load(path, tokenizer_config={"trust_remote_code": False})
    # Requantize once at startup. The downloaded 8-bit weights stay untouched.
    dequantize_model(model)
    nn.quantize(model, group_size=64, bits=4)
    mx.eval(model.parameters())
    mx.clear_cache()
    return model, tokenizer


def draft_text(source):
    # Guesses for the first token and spacing, never changes to the actual prompt.
    text = re.sub(r"^(嗯|呃|[Uu]m\b)[,，]?\s*", "", source)
    text = re.sub(r"(?<=[一-龥])(?=[A-Za-z])|(?<=[A-Za-z])(?=[一-龥])", " ", text)
    return " " + text[:1].upper() + text[1:]


def verify_draft(model, tokenizer, prompt, draft, limit):
    cache = make_prompt_cache(model)
    if not cache or not can_trim_prompt_cache(cache):
        return None
    pending = prompt
    output = []
    cursor = 0
    while len(output) < limit:
        # Reserve one prediction for the correction or EOS. All earlier
        # positions are checked against the model's causal greedy predictions.
        size = min(48, limit - len(output) - 1)
        block = draft[cursor:cursor + size]
        logits = model(mx.array([pending + block]), cache=cache)
        predictions = mx.argmax(logits[0, len(pending) - 1:, :], axis=-1).tolist()
        for accepted, token in enumerate(predictions):
            if token in tokenizer.eos_token_ids:
                return tokenizer.decode(output)
            output.append(token)
            if accepted == len(block) or token != block[accepted]:
                break
        # The rejected suffix is already in the KV cache. Replace it on
        # the next pass, starting with the model's actual next token.
        rejected = len(block) - accepted
        if rejected and trim_prompt_cache(cache, rejected) != rejected:
            return None
        pending = [token]
        cursor += accepted
        if token in draft[cursor:cursor + 6]:
            cursor = draft.index(token, cursor, cursor + 6) + 1
        elif not accepted:
            cursor = min(cursor + 1, len(draft))
    return None


def greedy(model, tokenizer, prompt, limit):
    chunks = []
    for chunk in stream_generate(model, tokenizer, prompt=prompt, max_tokens=limit):
        chunks.append(chunk.text)
        if chunk.finish_reason == "stop":
            return "".join(chunks)
    raise RuntimeError("Incomplete cleanup")


def cleanup(model, tokenizer, source, *, accelerate=True):
    prompt = tokenizer.encode(f"text: {source}\nout:")
    limit = min(2048, max(64, len(source) * 2))
    if len(prompt) >= 2048 or any(token in tokenizer.eos_token_ids for token in prompt):
        # Don't waste a long generation on a transcript unlikely to fit.
        # The app will use its non-truncating light cleanup.
        raise ValueError("Transcript outside cleanup limits")
    text = None
    if accelerate and len(prompt) <= 1024:
        try:
            draft = tokenizer.encode(draft_text(source), add_special_tokens=False)
            text = verify_draft(model, tokenizer, prompt, draft, limit)
        except Exception:
            # A failed verification must not leak a partial result or reuse
            # the speculative cache in the standard MLX generation below.
            text = None
    if not text:
        text = greedy(model, tokenizer, prompt, limit)
    if "FnSay" in source and "Fn Say" not in source:
        text = re.sub(r"(?<![a-zA-Z0-9_])Fn Say(?![a-zA-Z0-9_])", "FnSay", text)
    return text.strip()


def send(payload):
    print(json.dumps(payload, ensure_ascii=False), flush=True)


def main():
    with contextlib.redirect_stdout(sys.stderr):
        mx.set_default_device(mx.gpu)
        # Cache free buffers only, not a second model's worth of scratch
        # allocations while waiting for ASR on unified-memory Macs.
        mx.set_cache_limit(32 * 1024 * 1024)
        started = time.perf_counter()
        model, tokenizer = load_model(os.environ["FNSAY_SPOKENLY_MODEL"])
        loaded = time.perf_counter()
        cleanup(model, tokenizer, "嗯，今天下午见。")
        mx.clear_cache()
    send({
        "type": "ready", "device": "gpu", "bits": 4,
        "load_seconds": round(loaded - started, 3),
        "warmup_seconds": round(time.perf_counter() - loaded, 3),
    })
    for line in sys.stdin:
        uid = None
        try:
            request = json.loads(line)
            if request.get("type") == "shutdown":
                break
            uid = request["id"]
            if request.get("type") != "rewrite" or request.get("instruction"):
                raise ValueError("Cleanup only")
            started = time.perf_counter()
            with contextlib.redirect_stdout(sys.stderr):
                text = cleanup(model, tokenizer, request["text"])
            send({"type": "result", "id": uid, "text": text,
                  "seconds": round(time.perf_counter() - started, 3)})
        except Exception:
            send({"type": "error", "id": uid, "message": "Spokenly 未能完成整理"})


if __name__ == "__main__":
    main()
