# Qwen3-ASR 集成说明

原生应用通过 `QwenSpeechRecognitionService` 采集临时 WAV 音频，再由 `QwenModelClient` 启动常驻的 `runtime/qwen_asr_server.py`。通过 `FNSAY_ASR_ENGINE` 选择 `qwen`、`sensevoice`、`whisper`、`cohere`、`nemotron` 或 `phonon2`，`FNSAY_QWEN_MODEL` 指向已有本地模型目录。通过 JSON Lines 接收转写请求。支持以下 MLX 权重：

```text
MLX 4-bit: mlx-community/Qwen3-ASR-1.7B-4bit
MLX 8-bit: mlx-community/Qwen3-ASR-1.7B-8bit
MLX 4-bit: mlx-community/Qwen3-ASR-0.6B-4bit
MLX 8-bit: mlx-community/Qwen3-ASR-0.6B-8bit
MLX: mlx-community/SenseVoiceSmall
MLX 8-bit: mlx-community/cohere-transcribe-2.0-8bit
MLX 8-bit: mlx-community/cohere-transcribe-2.0-nano-8bit
MLX 8-bit: mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit
MLX: mlx-community/Phonon-2
MLX FP16: mlx-community/whisper-base-asr-fp16
MLX FP16: mlx-community/whisper-base.en-asr-fp16
```

```json
{"type":"transcribe","id":"...","audio":"/tmp/recording.wav","language":"English"}
```

自动识别省略 `language`，由 Qwen / Whisper 自行判断，SenseVoice 使用 `auto`。手动选择传 `Chinese` 或 `English`，后两种引擎映射为 `zh` 或 `en`。Base.en 固定 `en`。Whisper 仅使用 `transcribe` 任务；`prepare_whisper` 在进程内兼容 mlx-audio 0.5.3 的静音标记与 HF 词表的不同命名，避免错误屏蔽结束标记。

Cohere 使用 `auto`、`zh` 或 `en`，指定 `verbatim` 并关闭词级时间戳，整理和翻译仍由独立输出阶段决定。Nemotron 使用 `auto`、`zh-CN` 或 `en-US`，目前录音停止后才提交整段音频，不显示实时字幕。Phonon-2 仅支持英文，30 秒分块、2 秒重叠。

返回结果或取消时删除临时音频。选择本地识别时录音不上传；外部识别会发送音频，外部整理或翻译会发送转写文字。默认由 Spokenly 在本地整理，选择「原文」可跳过整理。

## 运行前提

- Apple Silicon Mac，推荐 16GB 以上内存。
- 开发环境使用 Python 3.12 的 `.venv-qwen-mlx`，依赖版本见 [README](../README.md)。旧版 mlx-audio 0.5.3 不包含 Cohere Transcribe 2 和 Phonon-2。

- 应用启动或切换识别后端后会启动常驻服务，并用短静音音频预热首次推理。如果立即开始口述，仍可能要等待服务就绪。
- 首次加载需要下载模型权重，之后由常驻进程复用模型。

带 `BUNDLE_RUNTIMES=1` 的构建会打包 Python 运行时及依赖，不含模型权重。

## Cohere 空闲后首次口述

常驻进程并不保证所有权重一直留在物理内存。已就绪的 Cohere 服务在开始录音、停录或取消时接收以下提示，不返回转写，也不接收音频：

```json
{"type":"recording","active":true}
{"type":"recording","active":false}
```

若距上次转写或启动预热至少 10 秒，后台线程在录音时只读访问连续参数的内存页，跳过词级时间戳模块。首轮可以持续到读完或停录，不再因超过 1.5 秒而放弃。每次最多扫描 512 KiB 后检查取消；每约 50 毫秒让出执行时间，再从下一块继续。停录、取消或收到正式请求后，不等待后台线程退出，每次录音的进度相互独立。

只有在首轮完成后才会刷新，间隔取 3 秒和上一轮用时两倍的较大值。仅在录音的前 30 秒内启动额外刷新，避免丢失取消提示后持续占用资源。预读不会进行推理，不锁定内存，也没有空闲保活定时器。Cohere 和 Spokenly 的 MLX 空闲缓冲区缓存上限分别为 64 和 32 MiB，不限制活跃模型权重。

`ready.recording_prefetch` 表示是否支持预读。Cohere 的 `result.seconds` 仍是整个服务处理时间，包含 `audio_seconds`（读取和重采样）。`prefetch` 表示在本次录音中已完成至少一轮 (`completed`)、尝试但没有完成一轮 (`partial`)、刚用过而跳过 (`recent`) 或未启动 (`skipped`)。前两种情况还返回 `prefetch_percent`（首轮已扫描的可预读参数字节比例，向下取整）及 `prefetch_seconds`（启动预读至首轮完成或停录的秒数）。此项与录音并行，不计入转写时间。100% 不保证停录时权重仍全部驻留。检查方法见[延迟复测](local-performance.md)。
