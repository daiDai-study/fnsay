# ASR 模型初测

> 这是首次发布前的历史测试。当前默认模型和 MLX 横向对比见[本机延迟测试](local-performance.md)。

测试机器：Apple M5，10 核，16GB 内存，macOS 26.5.1。音频为本机 `say` 生成的固定测试集，包含普通话、中英混说和粤语三段，采样率 16kHz。结果用于判断 macOS MVP 的第一版本地引擎，不等同于公开数据集上的 WER。

## 结果

| 模型 | 设备 / 精度 | 首次加载 | 热启动转写 | 流式实时因子 | 中文与粤语观察 |
| --- | --- | ---: | ---: | ---: | --- |
| Qwen3-ASR-1.7B | MPS / FP16 | 223.1s（含下载） | 0.97–1.43s/段 | 约 0.14（离线整段估算） | 普通话、粤语和中英混说样例均准确；能识别 Cantonese |
| VibeVoice-ASR-Streaming-1.5B | MPS / FP32 | 约 9min 下载，15s 加载 | 49.9–90.9s/段 | 6.38–11.18 | 普通话基本正确；粤语和中英混说错误较多，且带 Speaker 0 前缀 |

Qwen 的完整输出在 [`qwen3-asr-1.7b.json`](../benchmarks/results/qwen3-asr-1.7b.json)，VibeVoice 的完整输出在 [`vibevoice-asr-streaming-1.5b.json`](../benchmarks/results/vibevoice-asr-streaming-1.5b.json)。

## 结论

第一版 macOS 本地 ASR 应优先采用 Qwen3-ASR。它的模型卡明确覆盖 Cantonese 和 22 种中文方言，本机 MPS 热启动速度也足以支持“按 Fn 结束，再转写”的工作流。先不把 streaming 作为硬要求，用户按 Fn 开始、再按 Fn 结束后执行一次短音频转写。

v0.1.0 只提供 Qwen3-ASR 的 MLX 4-bit 和 8-bit 后端。MLX 8-bit 在当时的本机启动测试中加载约 2.07 秒、静音预热约 0.42 秒，两段热转写分别约 1.06 秒和 0.69 秒，因此当时默认使用 MLX 8-bit。

VibeVoice 的流式能力在架构上很有吸引力，但当前 Mac 结果不适合作为默认引擎：FP32 推理慢于实时 6–11 倍，且目标模型官方主要围绕 CUDA 验证。它可以保留为实验性后端，等 CPU 量化版或 Apple Silicon 优化实现成熟后再评估。

## 复现

```bash
uv venv .venv-qwen-mlx --python 3.12
uv pip install --python .venv-qwen-mlx/bin/python mlx mlx-audio

uv venv .venv-vibe --python 3.12
uv pip install --python .venv-vibe/bin/python -e benchmarks/VibeVoice psutil
brew install ffmpeg
./.venv-vibe/bin/python benchmarks/VibeVoice/demo/vibevoice_asr_streaming_inference_from_file.py \
  --model_path microsoft/VibeVoice-ASR-Streaming-1.5B \
  --audio_files benchmarks/audio/mandarin.wav benchmarks/audio/mixed.wav benchmarks/audio/cantonese.wav \
  --device mps --attn_implementation sdpa
```
