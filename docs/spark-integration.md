# Spark-X2.5 集成说明

默认整理使用 Spokenly。选择本地翻译或切换整理服务至 Spark 后，原生应用通过 `LocalTextModelClient` 启动常驻的 `runtime/spark_llm_server.py`，并使用 JSON Lines 发送转写文本。服务通过 Spark-MLX-LLM 加载 `XHToken/Spark-X2.5-1.7B`，提供 BF16 与 4-bit 两种模式。4-bit 模式在进程启动时量化内存中的权重，保留原始文件；具体耗时见[本机复测](local-performance.md)。

聊天模板设置 `enable_thinking=False`。整理默认要求保留原文语言、原意和语气；翻译使用独立的目标语言指令，不使用自定义整理提示词。生成上限按原文长度动态设置，最少 64、最多 2048 个 token。若达到长度上限而未正常结束，服务返回错误，避免粘贴半截文字。

开发环境从仓库根目录的 `.venv-spark/bin/python` 启动服务，也可以设置 `FNSAY_SPARK_PYTHON`。带 `BUNDLE_RUNTIMES=1` 的构建包含 Python 和 Spark-MLX-LLM，模型权重需另行下载。

应用启动后会立即在后台加载模型，并执行一次极短生成来预编译 MLX/Metal kernel。首次真实口述不再承担 Python 启动、权重加载和首次生成编译的成本。
