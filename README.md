# FnSay

**轻按一下，开口成文。** · Press Fn. Speak Freely.

FnSay 是一款开源的 macOS 中英文语音输入工具。把光标放进输入框，按一下 `Fn` 开始说话，再按一下，文字就会出现在光标处。默认在 Mac 上完成识别和整理，录音和文字无需上传。

![FnSay 主窗口：自动识别中英文口述，使用本地模型整理文字](docs/fnsay.webp)

新安装默认用 **Cohere Transcribe 2 完整版 8-bit** 自动识别中英文，再用 **Spokenly Cleanup 1 0.6B** 在本机以 4-bit 整理，不翻译。已有配置保留，可在「口述设置 → 服务 → 使用推荐组合」选择后保存。也可手动选择外部 OpenAI 兼容 API。

**[下载 FnSay.dmg](https://github.com/daiDai-study/fnsay/releases/latest/download/FnSay.dmg)** · Apple Silicon Mac（M 系列），macOS 15.0 或更高版本。首次使用需另行下载所选模型。

## 功能

- 按一下 `Fn` 开始录音，再按一下 `Fn` 结束录音。
- 悬浮条显示录音时长、转写、整理或翻译阶段；可取消或直接使用原文。
- 主窗口可直接切换本地模型：CPU 运行 TinyASR，MLX 运行 Cohere Transcribe 2（完整版 / Nano）、NVIDIA Nemotron 3.5、Phonon-2、Qwen3-ASR、SenseVoice Small 或 Whisper。
- 默认用 Spokenly 整理，也可选轻量规则、本地 Spark-X2.5-1.7B（4-bit 加速或原精度）或外部服务。
- 将最终文本自动插入录音开始时的光标位置，适用于 Codex、飞书及其他可编辑文本的 macOS 应用。
- 在应用内开始口述时，文字留在窗口中供编辑、复制；结果卡展示各阶段耗时。
- 本地模型按需下载，支持 Hugging Face、ModelScope 和自动选择下载源。
- 下载界面显示进度和速度，并支持暂停、继续、取消及移除模型。
- 首次启动提供初始化向导：选择并下载 ASR 模型，按需下载文本整理模型，然后用一句话完成测试。
- ASR 和文本整理均可选择本地模型或 OpenAI 兼容 API。
- Spark 和外部服务支持自定义整理提示词。

## 工作流程

```text
Fn 开始录音
      |
Fn 结束录音 ----> 取消
      |
      v
  本地识别模型（MLX / CPU）/ 外部 ASR API
      |
      +---- 原文 ----> 直接输出转写，不调用 LLM
      +---- 整理 ----> 本地 Spokenly / 轻量规则 / 本地 Spark / 外部 LLM
      +---- 翻译 ----> 本地 Spark / 外部 LLM
      |
      v
  插入录音开始时的光标位置
```

## 安装

### 直接安装（推荐）

1. 从 [GitHub Releases](https://github.com/daiDai-study/fnsay/releases/latest) 下载 `FnSay.dmg`，打开后将 `FnSay.app` 拖入「应用程序」。
2. 启动 FnSay，按提示授权麦克风和辅助功能。安装包使用本地 ad-hoc 签名，未经 Apple 公证。若 macOS 提示无法验证开发者，请先核对发布页中的 SHA-256，确认来源可信后在「系统设置 → 隐私与安全性」中选择「仍要打开」。
3. 在初始化向导中下载模型。默认组合约需下载 3.2 GB，无需另装 Python 或开发工具。

### 从源码构建

需要 Xcode Command Line Tools、Swift 5.9+、Python 3.12 和 [uv](https://docs.astral.sh/uv/)。在仓库根目录先按下方的[开发环境运行时](#开发环境运行时)准备 Python 依赖，再构建 macOS 应用：

```bash
./scripts/build-app.sh
open build/FnSay.app
```

### 本地打包

打包脚本使用 uv 管理的独立 Python 和 `scripts/requirements/` 中指定的依赖，不会复制开发环境或模型缓存。

```bash
uv python install 3.12.13
./scripts/package-release.sh
```

脚本在独立目录构建，校验应用签名和磁盘映像后输出 `build/FnSay.dmg` 及 SHA-256，不覆盖 `build/FnSay.app`。

### 开发环境运行时

本地推理服务使用两个常驻的 JSON Lines Python 进程，模型只加载一次。首次开发前准备运行时：

```bash
uv venv .venv-qwen-mlx --python 3.12
uv pip install --python .venv-qwen-mlx/bin/python mlx==0.33.0 mlx-audio==0.6.13 sentencepiece==0.2.3
uv pip install --python .venv-qwen-mlx/bin/python tinyasr-kit==0.1.0 av==19.1.0
uv pip install --python .venv-qwen-mlx/bin/python modelscope

uv venv .venv-spark --python 3.12
uv pip install --python .venv-spark/bin/python mlx mlx-lm modelscope
uv pip install --python .venv-spark/bin/python -e runtime/Spark-MLX-LLM
```

开发构建默认使用仓库根目录下的 `.venv-qwen-mlx/bin/python` 和 `.venv-spark/bin/python`。若 `.app` 已内置运行时，会优先使用内置版本。更新 `scripts/requirements/` 后可运行 `BUNDLE_RUNTIMES=1 ./scripts/build-app.sh release` 重新打包内置副本。如需指定解释器，可设置：

```bash
export FNSAY_QWEN_MLX_PYTHON=/path/to/python
export FNSAY_SPARK_PYTHON=/path/to/python
```

## 首次启动

从旧版升级时，请先退出旧应用以免抢占 `Fn`。FnSay 使用独立的应用标识，首次启动会导入已有的语言、模型及服务偏好，不会覆盖 FnSay 中已保存的设置。macOS 可能重新请求麦克风和辅助功能权限。

全新安装会打开初始化向导：

1. 按场景选择一个本地语音模型。已有用户保留原配置。
2. 下载所选 ASR 模型。ASR 是口述功能的必需组件。
3. 选择口述语言和输出方式。默认整理需下载 Spokenly（约 645 MB）；原文和轻量整理无需额外模型；使用本地翻译时需要下载 Spark。
4. 模型准备完成后按 `Fn` 说一句话，再按 `Fn` 结束，检查完整流程。

应用会在后台预热常驻推理服务，减少第一次真实口述的模型加载和 Metal kernel 编译开销。之后按 `Fn` 前会检查当前启用的模型是否已经下载；如果缺少模型，会立即提示前往设置下载，不会录音后再空转。

使用本地 Cohere 时，空闲至少 10 秒后开始录音，应用会尝试在说话期间预读模型；取消或停止录音就停止预读。遇到短句转写慢，点击「本次口述」右侧的转写时间 ⓘ，可查看录音长度、停录收尾、等待与通信、读取与重采样、模型识别耗时及首轮预读进度和用时。预读与录音同时进行，不计入停录后的转写耗时。详见[本机延迟测试](docs/local-performance.md)。

## 模型

主窗口点击「新模型」浏览，点击「Cohere 2 · 完整版」或其他模型卡片才会切换。完整版与 Nano 分开下载，可分别移除。「识别模型」菜单可选全部配置。只有英文专用模型会将口述语言固定为 English，切回双语模型时恢复原偏好。模型切换不改变输出方式。

| 识别模型 | 支持口述 | 适合 |
| --- | --- | --- |
| [Cohere Transcribe 2 完整版](https://huggingface.co/mlx-community/cohere-transcribe-2.0-8bit) · 8-bit | 中文、英文 | 约 2.57 GB，精度优先；支持自动识别和手动指定语言 |
| [Cohere Transcribe 2 Nano](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit) · 8-bit | 中文、英文 | 约 568 MB，日常单语口述；短句建议手动选语言 |
| [Nemotron 3.5 ASR 0.6B](https://huggingface.co/mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit) · 8-bit | 中文、英文 | 约 756 MB，低延迟双语备选，应用在结束录音后转写 |
| [Phonon-2](https://huggingface.co/mlx-community/Phonon-2) | 仅英文 | 约 350 MB，基于 Parakeet TDT v3 的英文专用模型 |
| [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) · INT4 | 普通话、英文 | 约 76 MB，CPU 离线识别；每次口述使用一种语言，短句建议手动选语言 |
| 极速 · SenseVoice Small | 中文、英文 | 短句、聊天；英文术语可能误识别 |
| Qwen3-ASR 0.6B 4-bit / 8-bit | 中文、英文 | 日常口述和中英混说，4-bit 对应「均衡」 |
| Qwen3-ASR 1.7B 4-bit / 8-bit | 中文、英文 | 专业词汇，8-bit 对应「精细」 |
| [Whisper Base](https://huggingface.co/mlx-community/whisper-base-asr-fp16) | 中文、英文 | 轻量备选；中文同音字、混说专名可能出错 |
| [Whisper Base.en](https://huggingface.co/mlx-community/whisper-base.en-asr-fp16) | 仅英文 | 英文口述，切回双语模型时恢复原语言偏好 |

在「新模型 → TinyASR」中选择并下载后即可使用。自动识别会在停录后用 TinyLID 为整段录音选择简体中文或英文，不会逐句切换。中英混说较多时建议使用 Qwen3-ASR。详见[本机复测和模型选型](docs/local-performance.md)。

全新安装的模型缓存位于 `~/.cache/fnsay/models`。若新目录不存在，会原地复用已有的 `~/.cache/open-typeless/models`，无需重新下载。可通过 `FNSAY_MODEL_CACHE` 指定其他目录；应用也兼容旧版 `OPEN_TYPELESS_` 前缀的缓存和 Python 路径设置。首次使用新模型需在启动向导或设置页面手动下载。

| 用途 | Hugging Face | ModelScope |
| --- | --- | --- |
| Cohere Transcribe 2 完整版 | `mlx-community/cohere-transcribe-2.0-8bit` | `mlx-community/cohere-transcribe-2.0-8bit` |
| Cohere Transcribe 2 Nano | `mlx-community/cohere-transcribe-2.0-nano-8bit` | `mlx-community/cohere-transcribe-2.0-nano-8bit` |
| Nemotron 3.5 ASR | `mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit` | `mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit` |
| Phonon-2 | `mlx-community/Phonon-2` | `mlx-community/Phonon-2` |
| TinyASR | `TelegramMessenger/TinyASR` | 不适用 |
| SenseVoice Small | `mlx-community/SenseVoiceSmall` | `mlx-community/SenseVoiceSmall` |
| Whisper Base | `mlx-community/whisper-base-asr-fp16` | `mlx-community/whisper-base-asr-fp16` |
| Whisper Base.en | `mlx-community/whisper-base.en-asr-fp16` | `mlx-community/whisper-base.en-asr-fp16` |
| Qwen3-ASR-1.7B · 4-bit | `mlx-community/Qwen3-ASR-1.7B-4bit` | `mlx-community/Qwen3-ASR-1.7B-4bit` |
| Qwen3-ASR-1.7B · 8-bit | `mlx-community/Qwen3-ASR-1.7B-8bit` | `mlx-community/Qwen3-ASR-1.7B-8bit` |
| Qwen3-ASR-0.6B · 4-bit | `mlx-community/Qwen3-ASR-0.6B-4bit` | `mlx-community/Qwen3-ASR-0.6B-4bit` |
| Qwen3-ASR-0.6B · 8-bit | `mlx-community/Qwen3-ASR-0.6B-8bit` | `mlx-community/Qwen3-ASR-0.6B-8bit` |
| Spokenly Cleanup 1 0.6B | `cserb/Spokenly-Cleanup-1-MLX-8bit` | 不适用 |
| Spark-X2.5-1.7B | `XHToken/Spark-X2.5-1.7B` | `XHToken/Spark-X2.5-1.7B` |

### 下载源选择

- **自动选择**：应用并行探测当前模型在 Hugging Face 和 ModelScope 的实际 HTTPS 仓库地址，各测试 3 次并取中位响应延迟，选择更快的可用源。
- **手动选择**：也可以固定使用 Hugging Face 或 ModelScope。Spokenly 仅从 Hugging Face 获取固定版本的 MLX 8-bit 权重，校验后在进程启动时量化为 4-bit，不改写原文件。
- **TinyASR**：固定从 Hugging Face 下载中英文识别包、TinyLID 和 Silero VAD，校验解压后占用约 95 MB。不下载其他语言包或训练权重。
- **下载控制**：下载页面显示百分比、已下载大小、速度和状态，并支持暂停、继续、取消。

ModelScope 下载需要运行时包含 `modelscope` 依赖，请按上面的命令安装。

### 本地存储

在「口述设置 → 模型管理」查看每个模型的磁盘占用和存储总览。总量包含 FnSay 目录及已知模型的 Hugging Face 共享缓存。下载中或暂停的模型暂不计入；「使用中」按已生效的服务配置判断，要移除时请先切换并保存。

- **移除**：只删除该模型的 FnSay 本地副本。如有可用的共享副本，移除后仍会显示已下载。
- **清除共享缓存**：单独确认后删除该模型的所有 Hugging Face 共享版本，其他应用可能需要重新下载。
- **清理下载残留**：取消下载会保留下载进度。确认清理后，删除由 FnSay 标记的未完成下载及下载器留下的 `.incomplete` 文件，不再能从这些文件续传。已安装的模型和共享缓存会保留。

删除前会显示预计释放空间，删除后自动重新统计。文件系统的共享数据块、快照等可能令实际可用空间变化与估算不同。

## 使用与权限

1. 启动 FnSay，确认菜单栏图标正在运行。
2. 将光标放到目标应用的输入框中。
3. 按 `Fn` 开始说话，再按 `Fn` 结束。
4. 等待识别和可选的整理或翻译完成，结果会自动插入原光标位置。

首次使用需要允许麦克风权限。全局快捷键和自动粘贴需要在“系统设置 > 隐私与安全性 > 辅助功能”中允许 FnSay。

**权限引导**：主窗口会显示缺少的权限。从旧版升级也要单独为 **FnSay** 授权，不能只开启 Open Typeless。点「开启辅助功能」后打开 FnSay 的开关；如果列表中没有它，点「+」选择正在使用的 FnSay.app。开启后应用会自动刷新状态。

如果口述已完成但未能发送粘贴指令，浮窗会显示原因。可直接「复制」，或授权后确认原应用中的输入位置再点「重试」。关闭浮窗不会清空本次结果；授权本身也不会自动补发。若目标应用不接受模拟粘贴，仍可从主窗口复制文字。

如果飞书或其他工具也注册了单独的 `Fn` 快捷键，请先关闭冲突的快捷键设置。

「口述语言」只控制语音识别。选「自动识别」让 ASR 判断语言，中英混说推荐 Qwen；如果短句识别不稳，手动选择「中文」或「English」。外部 ASR 的自动识别能力取决于服务商。主窗口的选择自动保存，不改变上一条结果。

- **原文**：直接返回转写，不调用语言模型。
- **整理**：Spokenly 去口头禅、处理改口并补标点，保留原文语言。例如 “Hello, what is your name?” 整理后仍应是英文。轻量规则无需 LLM，自定义提示词需选 Spark 或外部服务。
- **译成中文 / 译成英文**：只在明确选择后翻译，默认使用本地 Spark。翻译失败时保留原文并提示，不自动粘贴。

「极速 / 均衡 / 精细」是三个语音模型快捷选项，不改变输出方式。若结果与转写不同，可展开「查看原始转写」对照。

## 设置

设置页面将处理拆成两个阶段：

- **语音识别**：选择上表中的本地语音模型或外部 OpenAI 兼容 ASR 接口。
- **文字输出**：选择原文、整理或翻译。整理和翻译分别记住服务选择；共用 Spark 精度和外部 LLM 连接配置。自定义整理提示词不用于翻译。

外部接口使用以下标准端点：

```text
POST /audio/transcriptions
POST /chat/completions
```

API Key 不写入 macOS Keychain，只在当前进程内存中保存。文本整理 Prompt 可以直接编辑，适合指定保留语气、删除口头禅或保持原句风格。

## 网页原型

仓库中保留了一个用于快速验证交互的网页原型：

```bash
python3 -m http.server 4173
```

打开 <http://localhost:4173>。支持 Web Speech API 的浏览器可以直接体验录音识别；浏览器不支持时仍可手动输入文本测试整理流程。网页原型不包含 macOS 全局快捷键和本地 MLX 推理能力。

## 项目结构

```text
Sources/                 SwiftUI macOS 应用
runtime/                 ASR、Spokenly、Spark 常驻推理服务与模型下载脚本
runtime/Spark-MLX-LLM/   Spark 的 MLX 运行时
scripts/                 构建、打包和图标脚本
benchmarks/              ASR 性能测试与实验代码
docs/                    架构及模型集成说明
index.html               网页原型
app.js / styles.css      网页原型逻辑与样式
```

## 开发方向

- 继续优化首次启动和首次推理耗时。
- 增加真实用户语音的中文、英文及中英混说评测。
- 完善模型下载断点续传、校验和错误恢复。
- 扩展外部模型适配和配置导入导出。
- 完善签名、notarization 和面向公众的发布流程。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提交前请说明：

- macOS 版本和芯片型号；
- 使用的 ASR/LLM 模型及下载源；
- 是否使用本地模型或外部 API；
- 可复现问题的操作步骤和日志。

涉及模型或运行时改动时，请同步更新相关文档和测试说明。

## 许可证

FnSay 采用 [MIT 许可证](LICENSE)。第三方组件和模型适用各自的许可证及使用条款，详见[第三方声明](THIRD_PARTY_NOTICES.md)。
