# 第三方组件与模型

Open Typeless 会随源码分发或在运行时使用以下第三方项目。各项目的名称、代码和模型仍受其各自许可证及使用条款约束。

| 组件 | 用途 | 来源 | 许可证/说明 |
| --- | --- | --- | --- |
| MLX | Apple Silicon 上的机器学习运行时 | <https://github.com/ml-explore/mlx> | 以其仓库中的许可证为准 |
| mlx-audio | Qwen3-ASR 的 MLX 音频推理 | <https://github.com/Blaizzy/mlx-audio> | 以其仓库中的许可证为准 |
| mlx-lm | MLX 语言模型工具链 | <https://github.com/ml-explore/mlx-lm> | 以其仓库中的许可证为准 |
| Spark-MLX-LLM | Spark-X2.5 的 MLX 运行时 | <https://github.com/XHToken/Spark-MLX-LLM> | Apache-2.0；源码目录内保留原许可证 |
| Qwen3-ASR | 本地语音识别模型 | <https://huggingface.co/Qwen> | 按模型仓库许可证和 Qwen 使用条款执行 |
| Spark-X2.5-1.7B | 可选的本地文本整理模型 | <https://huggingface.co/XHToken/Spark-X2.5-1.7B> | 按模型仓库许可证和使用条款执行 |

模型权重不会随 Open Typeless 源码或 DMG 一起发布，由用户从 Hugging Face 或 ModelScope 下载。使用模型前请阅读对应模型仓库中的许可证、归属和使用限制。
