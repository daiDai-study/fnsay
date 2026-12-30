# 第三方组件与模型

FnSay 随源码或安装包分发的第三方组件，以及运行时使用的模型，适用各自的许可证及使用条款。

| 组件 | 用途 | 来源 | 许可证/说明 |
| --- | --- | --- | --- |
| MLX | Apple Silicon 上的机器学习运行时 | <https://github.com/ml-explore/mlx> | 以其仓库中的许可证为准 |
| mlx-audio | 本地语音识别模型的 MLX 音频推理 | <https://github.com/Blaizzy/mlx-audio> | 以其仓库中的许可证为准 |
| TinyASR / TinyLID | 本地语音识别和语言检测 | [引擎](https://github.com/dkaraush/tinyasr) · [模型](https://huggingface.co/TelegramMessenger/TinyASR) | Apache-2.0；语音活动检测使用 [Silero VAD](https://github.com/snakers4/silero-vad)（MIT） |
| tinyasr-kit | TinyASR 的 Python 绑定和原生运行库 | <https://github.com/ahmetoner/tinyasr-kit> | MIT、Apache-2.0；许可证随 Python 包分发 |
| PyAV | TinyASR 录音解码与重采样 | <https://github.com/PyAV-Org/PyAV> | BSD-3-Clause；随附的 FFmpeg 动态库适用各自的许可证 |
| Cohere Transcribe 2 完整版 | 默认本地识别 | [Cohere Labs](https://huggingface.co/CohereLabs/cohere-transcribe-2.0) · [MLX 8-bit](https://huggingface.co/mlx-community/cohere-transcribe-2.0-8bit) | Apache-2.0 |
| Cohere Transcribe 2 Nano | 可选本地识别 | [Cohere Labs](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano) · [MLX 8-bit](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit) | Apache-2.0 |
| NVIDIA Nemotron 3.5 ASR Streaming 0.6B | 可选本地识别 | [NVIDIA](https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b) · [MLX 8-bit](https://huggingface.co/mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit) | 原模型卡标注 OpenMDW 1.1，MLX 转换模型卡标注 NVIDIA Open Model License，使用或分发前请核对两者条款 |
| Phonon-2 | 可选本地英文识别 | [Fermion Research](https://huggingface.co/FermionResearch/Phonon-2) · [MLX 转换](https://huggingface.co/mlx-community/Phonon-2) | 权重 CC BY 4.0，© Fermion Research 和 NVIDIA；由 Parakeet TDT 0.6B v3 量化并重新打包，详见[归属说明](https://huggingface.co/mlx-community/Phonon-2/blob/main/NOTICE) |
| Whisper Base / Base.en | 可选的中英文与英文专用语音识别模型 | [Base](https://huggingface.co/mlx-community/whisper-base-asr-fp16)、[Base.en](https://huggingface.co/mlx-community/whisper-base.en-asr-fp16) | 两个 MLX 转换版本的模型卡均标注 Apache-2.0 |
| SentencePiece | SenseVoice 分词与解码 | <https://github.com/google/sentencepiece> | Apache-2.0 |
| SenseVoice Small | 可选的本地语音识别模型 | <https://huggingface.co/mlx-community/SenseVoiceSmall> | 非 Apache 模型，适用[原模型](https://huggingface.co/FunAudioLLM/SenseVoiceSmall)与转换版本标注的模型许可；使用或再分发前请核对条款 |
| mlx-lm | MLX 语言模型工具链 | <https://github.com/ml-explore/mlx-lm> | 以其仓库中的许可证为准 |
| Spark-MLX-LLM | Spark-X2.5 的 MLX 运行时 | <https://github.com/XHToken/Spark-MLX-LLM> | Apache-2.0；源码目录内保留原许可证 |
| Qwen3-ASR | 本地语音识别模型 | <https://huggingface.co/Qwen> | 按模型仓库许可证和 Qwen 使用条款执行 |
| Spokenly Cleanup 1 by Spokenly | 默认本地文字整理 | [原模型](https://huggingface.co/spokenly/cleanup-1) · [MLX 8-bit](https://huggingface.co/cserb/Spokenly-Cleanup-1-MLX-8bit) | Apache-2.0；© 2026 Spokenly，基于 Qwen3-0.6B-Base（© 2024 Alibaba Cloud）。运行时在内存中重新量化为 4-bit。再分发请保留 [NOTICE](https://huggingface.co/cserb/Spokenly-Cleanup-1-MLX-8bit/blob/main/NOTICE) 和许可证。 |
| Spark-X2.5-1.7B | 本地翻译及自定义整理 | <https://huggingface.co/XHToken/Spark-X2.5-1.7B> | 按模型仓库许可证和使用条款执行 |

模型权重不会随 FnSay 源码或 DMG 一起发布，由用户从 Hugging Face 或 ModelScope 下载。使用模型前请阅读对应模型仓库中的许可证、归属和使用限制。
