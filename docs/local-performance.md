# Apple Silicon 口述延迟与模型选型

以下历史测试保留录音中的原产品名和模型的实际输出。FnSay 改名后，文字整理基准中的混说样例使用新名称，比较数据时请注意输入差异。

## 默认组合：Cohere 完整版 + Spokenly

2026-12-25，Apple M5 / 16 GB，使用打包版的两套 Python 环境（语音 MLX 0.33.0，文字 MLX 0.32.2 / mlx-lm 0.31.3）。自动识别 48 kHz 合成语音，再把原始转写直接交给 Spokenly 4-bit 校验草稿。每项 5 轮、单位毫秒，三列分别取中位数，不含冷启动、界面和粘贴。

| 音频 | Cohere 2 完整版 | Spokenly | 两步总耗时 |
| --- | ---: | ---: | ---: |
| 中文 12.04s | 749 | 81 | 829 |
| 混说 8.34s | 471 | 70 | 541 |
| 英文 4.84s | 341 | 83 | 423 |

此前同机原型在这三条样例上的两步耗时分别为 389、266、202 ms，实际负载下延迟有波动。混说中的 `Open Typeless` 被识别为 `OpenType Plus`，英文 `lunch` 被识别为 `launch`；整理不能可靠还原 ASR 听错的词。这些样例不代表真实录音的准确率。

在 12 条手写中英文样例中，加速和常规贪心生成整理后的文字相同。另测独立文字服务，中文、混说、英文、中文改口各 5 轮中位数为 30、64、48、169 ms。改口较多时可复用的草稿较少。复测文字服务和离线回归：

```sh
.venv-spark/bin/python -B benchmarks/local_latency.py /path/to/spokenly --engine spokenly --rounds 5
.venv-spark/bin/python -B -m unittest -v Tests.test_spokenly
```

## TinyASR · INT4

2026-12-30，Apple M5 / 16 GB，Python 3.12、tinyasr-kit 0.1.0、CPU 4 线程，自动识别、贪心解码。常驻进程往返 5 轮中位数：普通话 11.50 秒录音用时 143 ms，混说 8.13 秒用时 105 ms，英文 1.75 秒用时 22 ms。不含启动、整理或粘贴。混说样例将 `Open Typeless` 写成 `Open Type Luc`，因此不建议用这组结果推断混说准确率。

`--engine tinyasr` 的模型目录为 `tinyASR/model-manifest.json` 中的 `path`。打包检查只需提前下载 TinyASR，使用系统 `say` 合成 48 kHz 普通话和 16 kHz 英文，分别验证手动指定语言和自动识别。

```sh
.venv-qwen-mlx/bin/python -B -m unittest Tests.test_tinyasr
.venv-qwen-mlx/bin/python -B benchmarks/local_latency.py /path/to/tinyASR/models/0b8ad96c026b --engine tinyasr --rounds 5
FNSAY_CHECK_WORKERS=1 FNSAY_CHECK_TINYASR=1 sh scripts/check.sh
```

## 空闲后第一句

结果卡中的「转写」从按下停录开始，到收到转写结果为止，**不含录音时长或整理**。点击转写时间旁的 ⓘ，可查看实际录音长度和分段耗时。Cohere 和 TinyASR 单独显示音频读取与重采样、模型识别。等待与通信是总耗时扣除停录和服务处理时间后的余量，可能包含等待模型启动、进程调度、队列、通信和界面回调，并不等于单独的排队时间。明细只用于当前结果，不另存录音或文字。

针对空闲后第一句延迟，Cohere 在录音期间尝试[分块预读](qwen-integration.md)，不会在空闲时定时运行推理。明细中的「录音时首轮预读」表示扫描进度和首轮实际用时，不是转写耗时的一部分，100% 也不代表所有参数仍在物理内存中。

### 6.30 秒短句与慢读验证

2026-12-25，M5 / 16 GB，Cohere 完整版，自动语言、原文模式。将 Tingting 合成的中文语音调速并补静音至 6.30 秒（48 kHz 单声道 Float32），每次先空闲 60 秒再模拟录音 6.30 秒。每版各测一次关闭和开启预读，包含进程通信和音频读取；用同一打包运行时，未启用麦克风。

| 预读策略 | 关闭预读的转写 | 开启预读的转写 | 首轮预读 |
| --- | ---: | ---: | --- |
| 旧版 1.5 秒截止 | 3.507s | 0.207s | 已完成 |
| 新版分块续读 | 0.495s | 0.365s | 100% / 0.332s |

两次首轮都顺利完成，且关闭预读的基线差异很大，不能据此推断版本间加速比。此次改动解决的是慢读时提前放弃的问题。`Tests.test_prefetch` 使用虚拟时钟模拟每页耗时 50 ms，检查跨过 1.5 秒后仍按序读完 100 页、取消不等待、后续刷新不覆盖首轮进度。`FNSAY_CHECK_NEW_ASR=1 FNSAY_CHECK_IDLE_ASR=1 FNSAY_CHECK_WORKERS=1 sh scripts/check.sh` 另测打包版的 Swift → Python 录音提示、耗时回传、转写一致性和连续使用时跳过预读。

另用打包版和同一份 6.30 秒文件，在独立测试进程内给预读线程每 60 块插入 30 ms 延时，未改变系统内存压力设置。空闲 30 秒、模拟录音 6.30 秒时，首轮预读 4.220 秒完成，随后转写 0.265 秒。空闲 11 秒、仅给 1.60 秒预读窗口时，停录时进度 43%，随后转写 0.271 秒。紧接着跳过预读转写 0.135 秒，三份文本一致。这验证慢读和中途停止的控制流程，不等同于真实换页耗时，不代表日常速度。

### 早期 1.5 秒截止策略的对照

2026-12-25 在相同的 M5 / 16 GB 上，用已就绪的完整版、自动语言和 48 kHz 合成语音交替开关预读。每次都等指定空闲时间，再模拟录音，计时从提交音频到收到转写结果，不含界面、停录和整理。

| 样本与条件 | 空闲 | 无预读 ASR (ms) | 预读 ASR (ms) |
| --- | ---: | ---: | ---: |
| 英文 3.71s，模拟录音 4s | 20s | 520、545 | 259、287 |
| 中文 4.16s，仅测 ASR | 15s | 746、594、666 | 280、281、411 |
| 中文 4.16s，同时运行 Spokenly，首轮 | 30s | 865、691 | 685、948 |
| 中文 4.16s，同时运行 Spokenly，最终打包版 | 30s | 1217、597 | 266、270 |

最终打包版的两次预读均完成。加上 Spokenly 整理，关闭预读时两步分别共 1325、689 ms，开启后分别共 354、360 ms。四次读取与重采样用时 30–51 ms，已计入 ASR。测试使用合成文件，没有启用麦克风。

以上是优化期间的对照，不是新旧发布包的整体对比。各组内转写相同。不同轮次改善幅度不稳定，系统负载和内存压缩会影响结果。短样本未复现反馈中的 8.92 秒，不能据此推断长时间空闲后的最坏延迟。

以下命令按 AB / BA 顺序重复测试，`--idle` 模式不输出转写文本。省略 `--cleanup-model` 只测识别，传入时同时测整理和两步总耗时。要测打包版，使用包内的 Python、`--worker` 和 `--cleanup-python` 路径，并设置 `PYTHONHOME` 为包内的 `Runtimes/Python` 绝对路径。

```sh
say -v Tingting -o benchmarks/audio/short.wav --file-format=WAVE --data-format=LEI16@48000 '你好，哒哒哒。现在测试一下语音识别。'
.venv-qwen-mlx/bin/python -B benchmarks/local_latency.py /path/to/cohereFull --engine cohere --sample benchmarks/audio/short.wav --idle 30 --recording 4.16 --rounds 2 --cleanup-model /path/to/spokenly
.venv-qwen-mlx/bin/python -B -m unittest -v Tests.test_prefetch
```

## 新模型复测

2026-12-25，Apple M5 / 16 GB，Python 3.12，MLX 0.33.0，mlx-audio 0.6.13。每个模型启动独立常驻进程，静音预热后用相同样本循环 5 次。表中单位为秒，取 JSON 请求至返回转写的中位数，**不含启动、整理、翻译或粘贴**。中文与混说为 16 kHz，英文为 48 kHz。Phonon-2 只测英文；其他模型不指定语言。

| 识别模型 | 中文 11.50s | 混说 8.13s | 英文 7.44s |
| --- | ---: | ---: | ---: |
| [Cohere Transcribe 2 完整版 8-bit](https://huggingface.co/mlx-community/cohere-transcribe-2.0-8bit) | 0.331 | 0.208 | 0.233 |
| [Cohere Transcribe 2 Nano 8-bit](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit) | 0.105 | 0.058 | 0.099 |
| [NVIDIA Nemotron 3.5 0.6B 8-bit](https://huggingface.co/mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit) | 0.132 | 0.098 | 0.147 |
| [Phonon-2](https://huggingface.co/mlx-community/Phonon-2) | — | — | 0.097 |
| Qwen3-ASR 0.6B 4-bit | 0.275 | 0.181 | 0.242 |
| SenseVoice Small | 0.037 | 0.031 | 0.061 |

四种新模型都能正确识别英文短句 “Hello, what is your name?”。在长一点的英文样本中，两款 Cohere 把时间写成 `3 30`，Nemotron 保留 `three thirty`，Phonon-2 写成 `by330` 并把 `the` 听成 `a`。混说样本中，Cohere 完整版将产品名写成 `OpenType Plus`，Nano 写成 `OpenTyplus`，Nemotron 写成 `Open Types` 并漏掉 `benchmark`；Nemotron 的中文开头把“嗯”转成了 `n`。因此中英混说仍优先推荐 Qwen。样本为系统合成语音，不能推断真实麦克风准确率或整体排名。

复测英文样本及新增模型（模型路径为已下载的本地目录）：

```sh
say -v Samantha -o benchmarks/audio/english48.wav --file-format=WAVE --data-format=LEI16@48000 'Please review the API documentation before the meeting on Friday. Send the final report to the engineering team by three thirty.'
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/cohereFull --engine cohere --rounds 5 --english benchmarks/audio/english48.wav
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/cohereNano --engine cohere --rounds 5 --english benchmarks/audio/english48.wav
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/nemotron35 --engine nemotron --rounds 5 --english benchmarks/audio/english48.wav
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/phonon2 --engine phonon2 --rounds 5 --english benchmarks/audio/english48.wav
```

`FNSAY_CHECK_WORKERS=1 FNSAY_CHECK_DEFAULTS=1 sh scripts/check.sh` 只验证打包后的默认组合（Cohere 完整版和 Spokenly）。可通过 `FNSAY_CHECK_APP` 指定已挂载的 `FnSay.app` 路径。

`FNSAY_CHECK_WORKERS=1 FNSAY_CHECK_NEW_ASR=1 FNSAY_CHECK_WHISPER=1 sh scripts/check.sh` 验证打包后的新旧模型、手动与自动语言选择以及 Spark 整理和翻译。需要提前下载对应权重。

### Cohere 完整版与 Nano：48 kHz 对照

同一台 M5，使用发布包内的运行时和转写脚本，自动识别，分别预热后各测 5 轮。Cohere 的预热增加了 48 kHz 静音重采样，让首次使用麦克风录音所需的依赖在后台加载。下列转写延迟不包括进程启动。

| 8-bit 版本 | 启动至就绪 | 中文 7.54s | 混说 7.82s | 英文 3.71s |
| --- | ---: | ---: | ---: | ---: |
| 完整版 | 4.289s | 0.209s | 0.201s | 0.121s |
| Nano | 1.796s | 0.107s | 0.110s | 0.059s |

Tingting 合成的「请把今天下午三点半的会议改到明天上午十点，记得通知产品和设计团队。」和 Samantha 合成的 “Please send the updated meeting notes to the design team before lunch.” 两款均逐字匹配（忽略标点，单条中文 CER、单条英文 WER 均为 0%）。另一条混说样本「请用 SwiftUI 调整 Open Typeless 的界面，然后在 Mac 上跑一遍 benchmark。」中完整版保留了 `SwiftUI`，Nano 写成 `Swift UI`，两者都将产品名写成 `OpenType Plus`。以上结果仅代表这三条合成音频。

## 原运行时基线

2026-12-25，Apple M5 / 16 GB，Python 3.12，MLX 0.32.2，mlx-audio 0.5.3。
在同一台 Mac 上，每个模型启动独立的常驻进程，等待 `ready`，按中文、中英混说、英文顺序循环 5 次。使用自动识别，Base.en 只测英文。表中为每种样例从写入 JSON 请求到收到结果的中位数，单位秒。启动列是单次从创建进程到静音预热完成的时间，**不计入转写**。音频来自 macOS `say` 合成样本，不是用户录音。

| 本地识别 | 启动 | 中文 11.50s | 混说 8.13s | 英文 1.74s |
| --- | ---: | ---: | ---: | ---: |
| [SenseVoice Small](https://huggingface.co/mlx-community/SenseVoiceSmall) | 1.54 | 0.034 | 0.030 | 0.020 |
| [Qwen3-ASR 0.6B 4-bit](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-4bit) | 2.89 | 0.438 | 0.227 | 0.131 |
| [Whisper Base](https://huggingface.co/mlx-community/whisper-base-asr-fp16) | 0.97 | 0.122 | 0.084 | 0.064 |
| [Whisper Base.en](https://huggingface.co/mlx-community/whisper-base.en-asr-fp16) | 0.86 | — | — | 0.036 |

这是同一版推理服务上的**选型对比**，不是同模型的代码加速比。真实麦克风、噪音、长句、后台负载、系统功耗策略、整理和粘贴均会影响体验。三段音频不足以推断总体字错率。不要把厂商 GPU 的高并发吞吐换算成 Mac 上的单次等待时间。

<details>
<summary>历史基线：旧版手动指定口述语言，非当前选项</summary>

| 本地识别 | 启动 | 普通话 11.50s | 混说 8.13s | 粤语 7.72s |
| --- | ---: | ---: | ---: | ---: |
| SenseVoice Small | 3.65 | 0.098 | 0.074 | 0.073 |
| Qwen3-ASR 0.6B 4-bit | 1.73 | 0.708 | 0.457 | 0.584 |
| [Qwen3-ASR 1.7B 8-bit](https://huggingface.co/mlx-community/Qwen3-ASR-1.7B-8bit) | 2.75 | 2.256 | 1.559 | 2.224 |

</details>

## 选择依据

- [SenseVoice](https://huggingface.co/FunAudioLLM/SenseVoiceSmall) 为非自回归模型，适合短句。自动模式混说把 `benchmark` 写成 `bechmark`，因此不是默认模型。长音频在约 30 秒附近寻找低能量切点；约 46 秒的重复普通话拼接样例保留了四次关键句，连续说话的断句风险仍需真实语料验证。
- 两种 Whisper 均约 148 MB，英文短句均正确，Base 中文把“杂乱”识别成“扎乱”，中英混说时专名和缩写有误。均为 FP16，不需要额外的推理环境。
- [Qwen3-ASR](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) 两种规格在普通话样例中输出一致，0.6B 混说保留了主要英文词，但中英文间空格较少，写作 `Open Typeless`；1.7B 输出为 `OpenTypeless`。旧版选项沿用持久化的 ID。
- 要跳过第二次推理，可选原文直出或轻量整理。轻量整理只移除带分隔符的独立“嗯、呃”，不改写词义、英文空格和换行。模型或 API 整理失败时也走轻量规则。
- 同一句普通话原文交给 [Spark-X2.5-1.7B](https://huggingface.co/XHToken/Spark-X2.5-1.7B) 整理，5 次中位数 BF16 为 **2.982s**，4-bit 为 **1.091s**。另一次 3 轮测量为 4.991s / 1.419s。4-bit 在启动时做内存量化，会增加加载工作，不减少原始下载大小。两者对“然后”的保留不同，且都保留了开头的“嗯”；自定义 Prompt 和专名需单独验证。要保留原文可在悬浮条选择「用原文」；已经发送给外部 API 的内容无法撤回。

## 操作路径

- 在外部输入框按 Fn 启动时记录目标应用和光标。若目标仍在前台则直接发送粘贴；需要切回应用时才等待 180ms，检查未激活就停止。主窗口发起时只展示结果，避免粘贴到应用自身。
- 下载完成即为选中的模型预热。设置窗口用草稿编辑，保存时按需切换模型，修改 Prompt 和首次试录复用现有进程。运行中不切换服务。结果卡计时包含 Swift 调用和可能的冷启动等待，不包含目标应用处理粘贴事件的时间。
- 后续优先在真实麦克风下测按键到文字出现的 p50 / p95，按录音时长、噪音、领域词分层统计错误率。很长的口述可试验边录边分段识别，但需先验证重复、漏字、边界标点及取消后的回收。

## 复测

`benchmarks/audio` 不随 Git 分发。准备 16 kHz 单声道 `mandarin.wav`、`mixed.wav`、`english.wav`，或用 `--audio` 指向同名样本目录。英文样本为 `say -v Samantha` 合成的 “Hello, what is your name?”，可另用 `--english` 指定路径。首次建环境见 README。以下模型目录必须已下载，可从应用缓存 `model-manifest.json` 的 `path` 或 Hugging Face 的 `snapshots/<revision>` 获取。测试脚本不联网下载权重。

```sh
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/qwen --rounds 5
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/sensevoice --engine sensevoice --rounds 5
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/whisperBase --engine whisper --rounds 5
.venv-qwen-mlx/bin/python benchmarks/local_latency.py /path/to/whisperEnglish --engine whisper --english-only --rounds 5
FNSAY_SPARK_BITS=16 .venv-spark/bin/python benchmarks/local_latency.py /path/to/spark --engine spark --rounds 5
FNSAY_SPARK_BITS=4 .venv-spark/bin/python benchmarks/local_latency.py /path/to/spark --engine spark --rounds 5
```

状态、隐私及取消检查：`sh scripts/check.sh`。运行 `FNSAY_SNAPSHOTS=1 sh scripts/check.sh` 可将引导、主窗口、录音、悬浮条、结果、设置及小窗口等界面图输出至 `.build/checks`。完成 `BUNDLE_RUNTIMES=1 ./scripts/build-app.sh release` 并备好普通话样例和对应权重后，运行 `FNSAY_CHECK_WORKERS=1 sh scripts/check.sh` 检查打包环境下的 Swift → Python → Qwen 0.6B 4-bit、SenseVoice、Spokenly、Spark 4-bit / BF16 通路；普通话样例需含“简单的版本”。另设 `FNSAY_CHECK_WHISPER=1` 可添加两份 Whisper 权重的检查。这些检查不注册全局快捷键，不使用麦克风或粘贴板。

**发布前另做冷启动检查**：退出 FnSay 和旧版应用，运行 `./scripts/build-app.sh release`，再运行 `swift Tests/LaunchCheck.swift`。这会通过 macOS 启动真实的 `build/FnSay.app`，检查主窗口是否出现，并保留应用运行。应用正常注册 Fn、预热模型，可能提示授权。若已有实例，检查仅确认窗口存在，不算冷启动。离屏截图无法覆盖 SwiftUI 在初始化 `@StateObject` 时创建其他窗口导致的布局重入。
