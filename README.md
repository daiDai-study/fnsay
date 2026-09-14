# Open Typeless

面向中文用户的开源、免费语音输入工具。Open Typeless 运行在 macOS 上，通过全局 `Fn` 快捷键完成录音、语音识别和文本插入；模型可以留在本机，也可以接入 OpenAI 兼容 API。

项目借鉴了 Typeless 的使用方式，但重点放在可替换的本地模型和中文输入体验上。当前版本先覆盖普通话与 English，粤语及其他方言仍在接入中。

> 当前版本面向 Apple Silicon Mac，最低要求 macOS 13。项目仍处于早期阶段，模型首次下载和首次推理可能需要较长时间。

## 功能

- 按一下 `Fn` 开始录音，再按一下 `Fn` 结束录音。
- 悬浮条提供动态录音状态、取消和确认操作；确认后显示“思考中”。
- 使用本地 MLX 运行 Qwen3-ASR，完成普通话或 English 语音识别。
- 可选使用本地 Spark-X2.5-1.7B 清理口头禅、重复表达和停顿。
- 将最终文本自动插入录音开始时的光标位置，适用于 CodeX、飞书及其他可编辑文本的 macOS 应用。
- 分为 ASR 和文本整理两个阶段；文本整理默认关闭，关闭后识别结果会直接插入，延迟更低。
- 本地模型按需下载，支持 Hugging Face、ModelScope 和自动选择下载源。
- 下载界面显示进度和速度，并支持暂停、继续、取消及移除模型。
- 首次启动提供初始化向导：选择并下载 ASR 模型，按需下载文本整理模型，然后用一句话完成测试。
- ASR 和文本整理均可选择本地模型或 OpenAI 兼容 API。
- Prompt 可在设置中编辑，用户可以决定如何处理重复、语气词和口语表达。

## 工作流程

```text
Fn 开始录音
      |
Fn 结束录音 ----> 取消
      |
      v
  本地 Qwen3-ASR / 外部 ASR API
      |
      +---- 文本整理关闭 ----> 直接插入当前光标
      |
      v
  本地 Spark / 外部 LLM API
      |
      v
  插入录音开始时的光标位置
```

## 安装

### 下载 DMG

从 GitHub Releases 下载 `Open-Typeless.dmg`，打开后将 `Open Typeless.app` 拖入 `Applications`，然后启动应用。

当前 DMG 使用 Apple Silicon 和本地 ad-hoc 签名，适合内部测试和小范围分发。公开发布时建议使用 Apple Developer ID 签名并进行 notarization，否则 macOS 可能显示“无法验证开发者”。安装包包含 Python、MLX Audio、Spark runtime 和 ModelScope 依赖，但不包含模型权重。

### 从源码构建

需要安装 Xcode Command Line Tools、Swift 5.9+ 和 Python 3.12。构建 macOS 应用：

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open "build/Open Typeless.app"
```

生成可分发的 DMG：

```bash
./scripts/package-release.sh
```

产物位于 `build/Open-Typeless.dmg`。

### 开发环境运行时

本地推理服务使用两个常驻的 JSON Lines Python 进程，模型只加载一次。首次开发前准备运行时：

```bash
uv venv .venv-qwen-mlx --python 3.12
uv pip install --python .venv-qwen-mlx/bin/python mlx mlx-audio
uv pip install --python .venv-qwen-mlx/bin/python modelscope

uv venv .venv-spark --python 3.12
uv pip install --python .venv-spark/bin/python mlx mlx-lm
uv pip install --python .venv-spark/bin/python -e runtime/Spark-MLX-LLM
```

开发构建默认使用仓库根目录下的 `.venv-qwen-mlx/bin/python` 和 `.venv-spark/bin/python`。如需指定解释器，可设置：

```bash
export OPEN_TYPELESS_QWEN_MLX_PYTHON=/path/to/python
export OPEN_TYPELESS_SPARK_PYTHON=/path/to/python
```

## 首次启动

首次启动会打开初始化向导：

1. 选择一个 Qwen3-ASR 本地模型。
2. 下载所选 ASR 模型。ASR 是口述功能的必需组件。
3. 按需开启“口述整理”，开启后再选择并下载 Spark 模型；关闭则跳过这一步。
4. 模型准备完成后按 `Fn` 说一句话，再按 `Fn` 结束，检查完整流程。

应用会在后台预热常驻推理服务，减少第一次真实口述的模型加载和 Metal kernel 编译开销。之后按 `Fn` 前会检查当前启用的模型是否已经下载；如果缺少模型，会立即提示前往设置下载，不会录音后再空转。

## 模型

本地模型缓存目录为 `~/.cache/open-typeless/models`。权重不会随应用安装包自动下载，必须在首次启动向导或设置页面手动点击下载。

| 用途 | Hugging Face | ModelScope |
| --- | --- | --- |
| Qwen3-ASR-1.7B · 4-bit | `mlx-community/Qwen3-ASR-1.7B-4bit` | `mlx-community/Qwen3-ASR-1.7B-4bit` |
| Qwen3-ASR-1.7B · 8-bit | `mlx-community/Qwen3-ASR-1.7B-8bit` | `mlx-community/Qwen3-ASR-1.7B-8bit` |
| Qwen3-ASR-0.6B · 4-bit | `mlx-community/Qwen3-ASR-0.6B-4bit` | `mlx-community/Qwen3-ASR-0.6B-4bit` |
| Qwen3-ASR-0.6B · 8-bit | `mlx-community/Qwen3-ASR-0.6B-8bit` | `mlx-community/Qwen3-ASR-0.6B-8bit` |
| Spark-X2.5-1.7B | `XHToken/Spark-X2.5-1.7B` | `XHToken/Spark-X2.5-1.7B` |

### 下载源选择

- **自动选择**：应用并行探测当前模型在 Hugging Face 和 ModelScope 的实际 HTTPS 仓库地址，各测试 3 次并取中位响应延迟，选择更快的可用源。
- **手动选择**：也可以固定使用 Hugging Face 或 ModelScope。
- **下载控制**：下载页面显示百分比、已下载大小、速度和状态，并支持暂停、继续、取消。
- **移除模型**：已下载模型可以在同一页面移除，释放本地缓存空间。

ModelScope 下载需要运行时包含 `modelscope` 依赖。发布包已经包含该依赖；从源码运行时请按上面的命令安装。

## 使用与权限

1. 启动 Open Typeless，确认菜单栏图标正在运行。
2. 将光标放到目标应用的输入框中。
3. 按 `Fn` 开始说话，再按 `Fn` 结束。
4. 等待识别和可选的文本整理完成，结果会自动插入原光标位置。

首次使用需要允许麦克风和语音识别权限。第一次向其他应用插入文字时，macOS 还会要求在“系统设置 > 隐私与安全性 > 辅助功能”中允许 Open Typeless。

macOS 没有公开的全局 Fn 快捷键优先级机制。同一时间只能由一个应用接收单独 `Fn`；如果飞书、Typeless 或其他工具已经注册该按键，需要关闭冲突设置。

语言选择当前只有：

- **普通话**：向 Qwen 传递 `Chinese`。
- **English**：向 Qwen 传递 `English`。

粤语和其他方言暂未接入，界面中的语言选择会直接影响 ASR 请求参数。

## 设置

设置页面将处理拆成两个阶段：

- **ASR**：选择本地 Qwen3-ASR（MLX 4-bit / 8-bit）或外部 OpenAI 兼容 ASR 接口。
- **文本整理**：选择本地 Spark 或外部 OpenAI 兼容 LLM，也可以关闭该阶段。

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
runtime/                 Qwen/Spark 常驻推理服务与模型下载脚本
runtime/Spark-MLX-LLM/   Spark 的 MLX 运行时
scripts/                 构建、打包和图标脚本
benchmarks/              ASR 性能测试与实验代码
docs/                    架构及模型集成说明
index.html               网页原型
app.js / styles.css      网页原型逻辑与样式
```

## 开发方向

- 继续优化首次启动和首次推理耗时。
- 增加粤语及更多中文方言的本地 ASR 方案。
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

Open Typeless 主项目代码采用 [MIT License](LICENSE)。仓库内的第三方组件和模型适用各自的许可证及使用条款，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
