# FnSay ASR 架构

## 目标

让 macOS 的录音、识别、文本整理和输出注入彼此独立。替换 ASR 模型时，不改动用户界面、全局快捷键和整理流程。

## 数据流

```text
全局快捷键 → 麦克风 → SpeechRecognitionServicing → Transcript
                                                   ↓
                                      TransformPipeline → TextInjector
```

实际运行时分为两个可独立配置的阶段：

```text
ASR provider（本地 MLX 或 CPU / OpenAI 兼容 API）
                    ↓
输出方式（原文直出 / 同语言整理 / 译成中文 / 译成英文）
                    ↓
                 TextInjector
```

设置由 `AppModel.services` 统一持有，设置窗口在 `SettingsView` 中编辑草稿，保存后生效。远程 provider 遵循 OpenAI 兼容接口；API Key 只在当前运行期间保留在内存中。`LocalModelManager` 共享下载状态，解析应用和 Hugging Face 缓存目录，下载完成时通知 `AppModel` 预热。

开始录音时固定本次口述语言，用于识别、整理和结果标注。`LocalTextModelClient` 按需保留一个常驻文字模型。默认的 `spokenly_cleanup_server.py` 仅接受无指令的整理请求，以 `text: {原文}\nout:` 为输入，使用 `.venv-spark` 中的 mlx-lm。模型从固定版本的 Hugging Face 仓库下载并校验权重，不采用其他快照。加载时关闭远程代码，在内存中从 8-bit 转为 4-bit。

Spokenly 以转写为草稿，每次并行核验最多 48 个 token，只保留模型贪心预测一致的前缀，丢弃不匹配部分的缓存并跟随模型修正。每次请求独立建缓存。超过 1024 个输入 token 或验证不可用时改用常规生成；输入达 2048 个 token 或未正常结束时回退轻量整理，不粘贴截断结果。

`PromptDefaults.instruction` 只给 Spark JSON-lines 服务或外部 `/chat/completions` 请求生成整理指令。载入偏好时，空值及完全匹配旧版强制中文的默认提示词会切换到新默认规则；自定义提示词保留。轻量规则不使用提示词。

自动模式不预设中文；ASR 识别后，纯拉丁字母转写使用英文整理指令。整理结束、自动粘贴前，`TextTransforms.changedLanguage` 检查明显的跨文字系统变化，包括中英混说丢失整类文字。发现异常时保留原始转写并提示。这是防止误翻译的兜底，不能识别同一文字系统内的语言变化。

仅在显式选择翻译模式时使用独立翻译指令，跳过仅含目标文字的转写。整理和翻译各自保存服务偏好，翻译默认使用本地 Spark，不能选择轻量规则。翻译失败或输出缺少目标文字时展示原文，取消自动粘贴。文字类别检查无法验证译文的语义准确性。

本地模型不接受设置界面中的任意字符串，统一由 `LocalModelDescriptor` 预定义目录管理。每个条目绑定模型 ID、运行环境和缓存检测逻辑，避免下载了应用无法启动的模型。

发布包把 MLX Audio、TinyASR、Spark 和 Python 运行时放在 `.app/Contents/Resources/Runtimes`。模型权重按需下载到 `~/.cache/fnsay/models`；升级时可复用旧版模型目录及已有的 Hugging Face 缓存。

`SpeechRecognitionServicing` 是唯一需要适配不同模型的边界。当前 Swift 应用中的实际接口位于 `Sources/FnSay/SpeechRecognitionService.swift`，概念如下：

```ts
protocol SpeechRecognitionServicing {
  var isOnDeviceRecognitionAvailable: Bool { get }
  func start(localeIdentifier: String, ...)
  func stop()
}
```

## 后端选择

- `apple-speech`: 保留的系统后端代码，不在当前服务选择器中。
- `qwen3-asr`: 使用 `mlx-audio` 的 MLX 4-bit、8-bit 权重，支持中英混说。
- `sensevoice`: 通过 `mlx-audio` 和 SentencePiece 在本地运行，适合低延迟短句。
- `cohere`: Transcribe 2 完整版和 Nano（均为 8-bit），使用各自的权重目录，逐字模式，不请求词级时间戳。
- `nemotron`: NVIDIA Nemotron 3.5 ASR 0.6B 8-bit，使用模型语言提示进行中英文转写。
- `phonon2`: 基于 Parakeet TDT v3 的英文专用语音识别模型，不支持中文。
- `tinyasr`: 在语音进程中通过 `tinyasr-kit` 的原生绑定直接加载本地 INT4 权重，不启动 MLX 或按需联网。PyAV 将录音解码为 16 kHz 单声道；指定语言时直接使用 `zh-Hans` 或 `en`，自动模式由 TinyLID 和 Silero VAD 为整段录音选一种语言。下载器只取固定版本的 `zh.tzf`、`en-ru-uk.tzf`、`tinylid.bin`、`silero_vad.onnx` 压缩包，校验后写入清单，不复用可能只包含训练权重的共享快照。
- `whisper`: 使用 `mlx-audio` 的 Base（中英文）及 Base.en（仅英文）。英文专用模型只覆盖当前有效语言，不覆盖双语偏好。
- `vibevoice`: 实验性流式后端；当前 MPS 推理慢于实时，不作为默认引擎。
- `browser`: 保留的零安装网页演示，调用 Web Speech API。

本地识别共享 Swift 服务接口和 JSON-lines 协议。后端切换只在空闲状态进行，通过 `UserDefaults` 保存选择。新安装默认 Cohere Transcribe 2 完整版 + Spokenly 整理，保留已保存的选择。「使用推荐组合」只改动识别服务、识别模型、输出方式和整理服务，不覆盖口述语言、翻译偏好、Spark 精度、自定义指令或外部连接。详见[本机延迟测试](local-performance.md)。

## 评测指标

每次模型变更至少记录：

1. CER/WER：中文字符错误率和英文单词错误率。
2. 端到端延迟：停止说话到最终文本出现的时间。
3. 标点与分段：长句、列表和中英混说的可读性。
4. 语言切换：自动识别与手动中英文提示在短句、口音和中英混说时的稳定性。

先用小而真实的脱敏样本集建立基线，再扩大数据。方言体验的关键是实测数据和词表反馈闭环，而不是只增加语言下拉选项。
