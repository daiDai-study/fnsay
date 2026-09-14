# Open Typeless ASR 架构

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
ASR provider（本地 Qwen / OpenAI 兼容 API）
                    ↓
文本整理 provider（关闭 / 本地 Spark / OpenAI 兼容 API）
                    ↓
                 TextInjector
```

设置由 `AppModel` 统一持有，并通过 `SettingsView` 编辑。远程 provider 遵循 OpenAI 兼容接口；API Key 不写入磁盘，只在当前运行期间保留在内存中。`LocalModelManager` 只负责检查 Hugging Face 缓存和启动主动下载，不参与识别或整理请求。

文本整理指令也属于 provider 配置的一部分。`AppModel.textProcessingPrompt` 会随每次整理请求传入 Spark JSON-lines 服务或外部 `/chat/completions` 请求，因此本地和远程整理遵循同一套用户规则。

本地模型不接受设置界面中的任意字符串，统一由 `LocalModelDescriptor` 预定义目录管理。每个条目绑定模型 ID、运行环境和缓存检测逻辑，避免下载了应用无法启动的模型。

发布包把 MLX Audio、Spark 和 Python 运行时放在 `.app/Contents/Resources/Runtimes`，而模型权重仍放在 Hugging Face 缓存并由用户手动下载。这样安装包可以离线启动应用和显示设置，同时避免把数 GB 的权重复制给每个用户。

`SpeechRecognitionServicing` 是唯一需要适配不同模型的边界。当前 Swift 应用中的实际接口位于 `Sources/OpenTypeless/SpeechRecognitionService.swift`，概念如下：

```ts
protocol SpeechRecognitionServicing {
  var isOnDeviceRecognitionAvailable: Bool { get }
  func start(localeIdentifier: String, ...)
  func stop()
}
```

## 后端选择

- `apple-speech`: macOS MVP 的系统后端；支持普通话、粤语和英语，部分语言可使用系统端侧识别。
- `qwen3-asr`: 当前推荐的 macOS 本地后端；使用 `mlx-audio` 的 MLX 4-bit、8-bit 权重，模型卡覆盖 Cantonese 和 22 种中文方言。
- `funasr`: 下一优先级的本地中文后端，适合继续探索普通话、粤语和中英混说。
- `whisper`: 作为通用多语言和离线兜底；通过 whisper.cpp 或独立本地进程提供服务。
- `vibevoice`: 实验性流式后端；当前 MPS 推理慢于实时，不作为默认引擎。
- `browser`: 保留的零安装网页演示，调用 Web Speech API。

界面展示当前模型、运行后端、量化等级、语言和运行状态。Apple Speech 只有在 `supportsOnDeviceRecognition` 为真时才显示“本地”，避免把系统可能使用的在线识别误报为离线。

Qwen3-ASR 的 MLX 4-bit 和 8-bit 后端共享同一个 Swift 服务接口和 JSON-lines 协议。后端切换只在空闲状态进行，并通过 `UserDefaults` 保存用户选择。新安装默认使用 MLX 8-bit：本机实测模型加载约 2.07 秒、预热约 0.42 秒。

## 评测指标

每次模型变更至少记录：

1. CER/WER：中文字符错误率和英文单词错误率。
2. 端到端延迟：停止说话到最终文本出现的时间。
3. 标点与分段：长句、列表和中英混说的可读性。
4. 方言切换：同一句话在普通话、粤语及口音场景下的稳定性。

先用小而真实的脱敏样本集建立基线，再扩大数据。方言体验的关键是实测数据和词表反馈闭环，而不是只增加语言下拉选项。
