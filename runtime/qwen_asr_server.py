#!/usr/bin/env python3
"""Persistent JSON-lines bridge for the native macOS app."""

import contextlib
import json
import os
import sys
import threading
import time
import traceback
from dataclasses import dataclass, field
from pathlib import Path

os.environ.setdefault("HF_HUB_DISABLE_PROGRESS_BARS", "1")
os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")


def send(payload: dict) -> None:
    print(json.dumps(payload, ensure_ascii=False), flush=True)


@dataclass
class _Recording:
    started: float = field(default_factory=time.monotonic)
    cancelled: threading.Event = field(default_factory=threading.Event)
    # Publish progress and the completion timestamp in one assignment.
    first_pass: tuple[int, float | None] = (0, None)


class RecordingPrefetch:
    """Page in immutable Cohere buffers while recording, never queue dummy decoding."""

    # A fault inside sum() can stall the Python reader, so check for stop
    # requests between small blocks and yield periodically during slow scans.
    BLOCK = 512 * 1024
    SLICE = 0.05
    REFRESH = 3.0
    # Limit optional refreshes if a stop hint is lost. The first pass is
    # bounded by the number of blocks, not a short wall-clock timeout.
    REFRESH_WINDOW = 30.0

    def __init__(self, parameters):
        self.page = os.sysconf("SC_PAGE_SIZE")
        self.views = []
        for array in parameters:
            # Obtain zero-copy views on the MLX thread only. Some layouts
            # cannot expose a contiguous buffer; skip them rather than copy.
            try:
                view = memoryview(array)
                if view.nbytes >= self.page and view.c_contiguous:
                    self.views.append(view.cast("B").toreadonly())
            except (TypeError, ValueError, BufferError, RuntimeError):
                continue
        self.total = sum(map(len, self.views))
        self.last_use = time.monotonic()
        self.recording = None
        self.thread = None
        self.timing = {"prefetch": "skipped"}

    def begin(self):
        if not self.views or self.recording is not None:
            return
        if time.monotonic() - self.last_use < 10:
            self.timing = {"prefetch": "recent"}
            return
        # Keep progress local to this recording. A cancelled thread finishing
        # its last block must not update the next recording's measurements.
        self.recording = _Recording()
        self.thread = threading.Thread(target=self._run, args=(self.recording,), daemon=True)
        try:
            self.thread.start()
        except RuntimeError:
            self.recording = None
            self.timing = {"prefetch": "skipped"}

    def stop(self):
        # Do not join here: even a single page fault can stall under pressure.
        current = self.recording
        if current is None:
            return
        current.cancelled.set()
        self.recording = None
        size, finished = current.first_pass
        end = time.monotonic() if finished is None else finished
        self.timing = {
            "prefetch": "completed" if finished is not None else "partial",
            "prefetch_percent": size * 100 // self.total,
            "prefetch_seconds": round(end - current.started, 3),
        }

    def take_timing(self):
        self.stop()
        timing, self.timing = self.timing, {"prefetch": "skipped"}
        return timing

    def _run(self, recording):
        # Only refresh after a complete pass. A slow first pass uses all
        # available recording time, without restarting at the first weight.
        # Back off on a busy Mac rather than continuously churning pages.
        while not recording.cancelled.is_set():
            started = time.monotonic()
            self._touch(recording)
            elapsed = time.monotonic() - started
            delay = max(self.REFRESH, elapsed * 2)
            if time.monotonic() + delay >= recording.started + self.REFRESH_WINDOW:
                return
            if recording.cancelled.wait(delay):
                return

    def _touch(self, recording):
        # The nested loops are the cursor: yielding never resets either
        # offset. No MLX operations or audio access on this thread.
        next_yield = time.monotonic() + self.SLICE
        touched = 0
        for view in self.views:
            for start in range(0, len(view), self.BLOCK):
                if recording.cancelled.is_set():
                    return
                end = min(start + self.BLOCK, len(view))
                sum(view[start:end:self.page])
                touched += end - start
                now = time.monotonic()
                if recording.first_pass[1] is None:
                    recording.first_pass = (touched, now if touched == self.total else None)
                if now >= next_yield:
                    if recording.cancelled.wait(0.001):
                        return
                    next_yield = time.monotonic() + self.SLICE


class TinyASR:
    """Use local files directly: the kit's high-level Transcriber can download on demand."""

    def __init__(self, directory: Path):
        from tinyasr_kit._native import LanguageIdentifier, Recognizer

        vad = directory / "silero_vad.onnx"
        self.identifier = LanguageIdentifier(directory / "tinylid.bin", vad, threads=4)
        self.recognizers = {
            code: Recognizer(directory / name, vad, paragraphs=None, threads=4)
            for code, name in (("zh-Hans", "zh.tzf"), ("en", "en-ru-uk.tzf"))
        }

    def transcribe(self, samples, language):
        if language:
            code = {"Chinese": "zh-Hans", "English": "en"}.get(language)
            if not code:
                raise ValueError(f"TinyASR 不支持此口述语言：{language}")
        else:
            # TinyLID needs at most 30 seconds of speech. Skip silent windows
            # without discarding the original audio for full-context decoding.
            window = 60 * 16000
            for start in range(0, len(samples), window):
                detected = self.identifier.detect(samples[start:start + window], list(self.recognizers))
                if detected:
                    code = detected[0]
                    break
            else:
                return "", None

        words = []
        for piece in self.recognizers[code].transcribe(samples, code, beam_size=1):
            for word in piece:
                if not word.get("join"):
                    words.append(" ")
                words.append(word["text"])
        return "".join(words).strip(), "Chinese" if code == "zh-Hans" else "English"


def prepare_whisper(model):
    # mlx-audio 0.5.3 looks for <|nospeech|>. These HF tokenizers use
    # <|nocaptions|> instead. The missing token resolves to EOS, so the
    # decoder would suppress EOS and keep generating after the utterance.
    decoder = model.get_tokenizer()
    if decoder.no_speech == decoder.eot:
        tokenizer = decoder.hf_tokenizer
        lookup = tokenizer.convert_tokens_to_ids
        if lookup("<|nocaptions|>") in (None, decoder.eot):
            raise RuntimeError("Whisper 分词器缺少静音标记")
        tokenizer.convert_tokens_to_ids = lambda token: lookup(
            "<|nocaptions|>" if token == "<|nospeech|>" else token
        )


def transcribe(model, audio, language: str | None, engine: str) -> str:
    if engine == "qwen":
        # The CLI wrapper also writes the transcript to stdout/stderr.
        return model.generate(audio, language=language, verbose=False).text.strip()

    code = {"Chinese": "zh", "English": "en"}.get(language)
    if engine == "cohere":
        return model.generate(
            audio, language=code or "auto", transcript_mode="verbatim", word_timestamps=False,
        ).text.strip()
    if engine == "nemotron":
        import mlx.core as mx

        prompt = {"zh": "zh-CN", "en": "en-US"}.get(code, "auto")
        waveform = audio if isinstance(audio, str) else mx.array(audio)
        return model.generate(waveform, language=prompt).text.strip()
    if engine == "phonon2":
        import mlx.core as mx

        if code == "zh":
            raise ValueError("Phonon-2 仅支持英文口述")
        waveform = audio if isinstance(audio, str) else mx.array(audio)
        return model.generate(waveform, chunk_duration=30, overlap_duration=2).text.strip()
    if engine == "whisper":
        if not model.is_multilingual:
            if code == "zh":
                raise ValueError("Whisper Base.en 仅支持英文口述")
            code = "en"
        return model.generate(
            audio, language=code, task="transcribe", temperature=0.0,
            return_timestamps=False, condition_on_previous_text=False,
        ).text.strip()

    from mlx_audio.stt.utils import load_audio
    from mlx_audio.stt.models.qwen3_asr.qwen3_asr import split_audio_into_chunks
    import numpy as np

    samples = np.asarray(load_audio(audio) if isinstance(audio, str) else audio)
    # Bound attention memory on long dictations. Split near a low-energy boundary.
    chunks = split_audio_into_chunks(samples, sr=16000, chunk_duration=30.0)
    texts = [model.generate(chunk, language=code or "auto", use_itn=True).text.strip() for chunk, _ in chunks]
    return ("" if code == "zh" else " ").join(filter(None, texts))


def main() -> None:
    backend = os.environ.get("FNSAY_QWEN_BACKEND", "mlx").lower()
    engine = os.environ.get("FNSAY_ASR_ENGINE", "qwen")
    model_id = os.environ.get("FNSAY_QWEN_MODEL", "mlx-community/Qwen3-ASR-1.7B-8bit")

    with contextlib.redirect_stdout(sys.stderr):
        started = time.perf_counter()
        import numpy as np
        if engine == "tinyasr":
            from tinyasr_kit import load_audio as load_tinyasr_audio

            backend, device = "tinyasr", "cpu"
            model = TinyASR(Path(model_id))
        else:
            if backend != "mlx" or engine not in ("qwen", "sensevoice", "whisper", "nemotron", "cohere", "phonon2"):
                raise ValueError(f"不支持的 ASR 后端：{backend}/{engine}")
            from mlx_audio.stt.utils import load_model

            if engine == "sensevoice":
                import sentencepiece  # noqa: F401 — mlx-audio otherwise silently skips the decoder
            if engine == "cohere":
                import mlx.core as mx
                mx.set_cache_limit(64 * 1024 * 1024)
            model = load_model(model_id)
            if engine == "whisper":
                prepare_whisper(model)
            if engine == "sensevoice" and getattr(model, "_tokenizer", None) is None:
                raise RuntimeError("SenseVoice 分词器未加载，请检查模型文件和 sentencepiece")
            device = "mlx-gpu"
        load_seconds = time.perf_counter() - started

        # Warm the first audio inference and Metal kernels with a short silent
        # clip. A failure here should not prevent the real service from starting.
        warmup_started = time.perf_counter()
        prefetch = None
        try:
            if engine == "cohere":
                # Capture keeps the Mac input rate. Load the 48 kHz resampler
                # here so its first import doesn't block the first dictation.
                from mlx_audio.stt.utils import resample_audio

                silence = resample_audio(np.zeros(48000, dtype=np.float32), 48000, model.sample_rate)
                model.generate(silence, language="auto", transcript_mode="verbatim",
                               word_timestamps=False, max_tokens=1)
                mx.clear_cache()
                from mlx.utils import tree_flatten
                # Timestamp heads are never evaluated for plain dictation.
                prefetch = RecordingPrefetch(
                    array for name, array in tree_flatten(model.parameters())
                    if not name.startswith(("word_timestamp_head.", "word_boundary_head."))
                )
            elif engine == "tinyasr":
                model.transcribe(np.zeros(16000, dtype=np.float32), None)
            else:
                silence = np.zeros(16000, dtype=np.float32)
                transcribe(model, silence, None, engine)
        except Exception:
            traceback.print_exc(file=sys.stderr)
        warmup_seconds = time.perf_counter() - warmup_started

    send({
        "type": "ready",
        "backend": backend,
        "model": model_id,
        "device": device,
        "recording_prefetch": bool(prefetch and prefetch.views),
        "load_seconds": round(load_seconds, 3),
        "warmup_seconds": round(warmup_seconds, 3),
    })

    for line in sys.stdin:
        request = {}
        try:
            request = json.loads(line)
            if request.get("type") == "recording":
                if prefetch:
                    if request.get("active"):
                        prefetch.begin()
                    else:
                        prefetch.stop()
                continue
            if prefetch:
                prefetch.stop()
            if request.get("type") == "shutdown":
                break
            if request.get("type") != "transcribe":
                continue

            request_id = request["id"]
            started = time.perf_counter()
            timing = {}
            with contextlib.redirect_stdout(sys.stderr):
                language = request.get("language") or None
                audio = request["audio"]
                if engine == "cohere":
                    # Same mono float32 loader and target rate as generate(path).
                    from mlx_audio.stt.utils import load_audio

                    timing = prefetch.take_timing() if prefetch else {"prefetch": "skipped"}
                    audio = load_audio(audio, sr=model.sample_rate)
                    timing["audio_seconds"] = round(time.perf_counter() - started, 3)
                if engine == "tinyasr":
                    audio = load_tinyasr_audio(audio)
                    timing["audio_seconds"] = round(time.perf_counter() - started, 3)
                    text, language = model.transcribe(audio, language)
                else:
                    text = transcribe(model, audio, language, engine)
            if prefetch:
                prefetch.last_use = time.monotonic()
            send({
                "type": "result",
                "id": request_id,
                "text": text,
                "language": language,
                "seconds": round(time.perf_counter() - started, 3),
                **timing,
            })
        except Exception as error:
            send({
                "type": "error",
                "id": request.get("id") if isinstance(request, dict) else None,
                "message": str(error),
            })
            traceback.print_exc(file=sys.stderr)

    if prefetch:
        prefetch.stop()


if __name__ == "__main__":
    main()
