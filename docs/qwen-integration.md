# Qwen3-ASR 集成说明

原生应用通过 `QwenSpeechRecognitionService` 采集临时 WAV 音频，再由 `QwenModelClient` 启动一个常驻的 `runtime/qwen_asr_server.py`。服务启动后加载一次 Qwen3-ASR-1.7B，通过 JSON Lines 接收转写请求。当前只使用适配 Apple Silicon 的 `mlx-audio` MLX 权重：

```text
MLX 4-bit: mlx-community/Qwen3-ASR-1.7B-4bit
MLX 8-bit: mlx-community/Qwen3-ASR-1.7B-8bit
```

```json
{"type":"transcribe","id":"...","audio":"/tmp/recording.wav","language":"Cantonese"}
```

返回结果后，临时音频立即删除，文本交给本地 Spark-X2.5-1.7B 整理；Spark 不可用时才使用 `TextTransforms` 兜底。应用不会把录音写入历史记录，也不会把录音上传云端。

## 运行前提

- Apple Silicon Mac，推荐 16GB 以上内存。
- Python 3.12 环境。
- 需要 `mlx` 和 `mlx-audio`，并使用 `.venv-qwen-mlx` 环境。

应用启动或切换识别后端后会立刻启动常驻服务，并用短静音音频预热首次推理。模型加载和 Metal kernel 初始化因此发生在用户口述之前。
- 首次加载需要下载模型权重，之后由常驻进程复用模型。

应用启动时如果找不到 Python 环境，首页仍然可以打开，但点击口述会提示本地运行环境不可用。生产版需要把 Python runtime 和模型下载流程纳入安装器，不应依赖用户手动创建 `.venv-qwen-mlx`。
