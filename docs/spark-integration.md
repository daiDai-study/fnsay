# Spark-X2.5 集成说明

原生应用通过 `SparkModelClient` 启动常驻的 `runtime/spark_llm_server.py`，并使用 JSON Lines 发送转写文本。服务通过 Spark-MLX-LLM 加载 `XHToken/Spark-X2.5-1.7B`，在 Apple Silicon 的 MLX GPU 上使用 BF16 推理。

聊天模板设置 `enable_thinking=False`，因此应用只接收整理后的正文，不展示思考过程。提示词要求去掉口头禅、重复表达和无意义停顿，同时保留原意和语气。生成预算按原文长度动态设置，从 32 个 token 起，长文本最多 192 个 token，避免无意义等待。

开发环境从仓库根目录的 `.venv-spark/bin/python` 启动服务，也可以设置 `OPEN_TYPELESS_SPARK_PYTHON`。当前 app 包只包含 bridge 脚本，Python、Spark-MLX-LLM 依赖和模型缓存仍由开发环境提供。

应用启动后会立即在后台加载模型，并执行一次极短生成来预编译 MLX/Metal kernel。首次真实口述不再承担 Python 启动、权重加载和首次生成编译的成本。
