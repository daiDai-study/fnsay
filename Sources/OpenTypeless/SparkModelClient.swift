import Foundation

final class SparkModelClient {
    private let queue = DispatchQueue(label: "org.opentypeless.spark-client")
    private var process: Process?
    private var inputPipe: Pipe?
    private var outputBuffer = Data()
    private var callbacks: [String: (Result<String, Error>) -> Void] = [:]

    func warmUp() {
        queue.async { [weak self] in self?.startIfNeeded() }
    }

    func rewrite(_ text: String, instruction: String, completion: @escaping (Result<String, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.startIfNeeded()
            guard let inputPipe = self.inputPipe else {
                completion(.failure(ClientError.runtimeUnavailable))
                return
            }
            let id = UUID().uuidString
            self.callbacks[id] = completion
            do {
                let payload: [String: Any] = [
                    "type": "rewrite", "id": id, "text": text, "instruction": instruction,
                ]
                let data = try JSONSerialization.data(withJSONObject: payload)
                inputPipe.fileHandleForWriting.write(data + Data([0x0A]))
            } catch {
                self.callbacks.removeValue(forKey: id)
                completion(.failure(error))
            }
        }
    }

    private func startIfNeeded() {
        if process?.isRunning == true { return }
        guard let python = RuntimeLocator.python(environmentName: ".venv-spark"),
              let script = Bundle.main.url(forResource: "spark_llm_server", withExtension: "py") else { return }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = python
        process.arguments = [script.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = error
        let modelPath = LocalModelManager.modelPath(for: .spark)
        process.environment = RuntimeLocator.environment(for: python, merging: [
            "PYTHONUNBUFFERED": "1",
            "PYTHONDONTWRITEBYTECODE": "1",
            "OPEN_TYPELESS_SPARK_MODEL": modelPath ?? "XHToken/Spark-X2.5-1.7B",
        ])
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.consume(data) }
        }
        error.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let message = String(data: data, encoding: .utf8) { NSLog("Spark: %@", message) }
        }
        process.terminationHandler = { [weak self] _ in
            self?.queue.async { self?.failAll(ClientError.runtimeStopped) }
        }
        do {
            try process.run()
            self.process = process
            self.inputPipe = input
        } catch { failAll(error) }
    }

    private func consume(_ data: Data) {
        outputBuffer.append(data)
        while let newline = outputBuffer.firstIndex(of: 0x0A) {
            let line = outputBuffer[..<newline]
            outputBuffer.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = object["type"] as? String,
                  type != "ready",
                  let id = object["id"] as? String,
                  let callback = callbacks.removeValue(forKey: id) else { continue }
            if type == "result" { callback(.success(object["text"] as? String ?? "")) }
            else { callback(.failure(ClientError.rewriteFailed(object["message"] as? String ?? "未知错误"))) }
        }
    }

    private func failAll(_ error: Error) {
        let pending = callbacks.values
        callbacks.removeAll()
        pending.forEach { $0(.failure(error)) }
    }

    enum ClientError: LocalizedError {
        case runtimeUnavailable
        case runtimeStopped
        case rewriteFailed(String)
        var errorDescription: String? {
            switch self {
            case .runtimeUnavailable: return "找不到 Spark 本地运行环境"
            case .runtimeStopped: return "Spark 本地进程已停止"
            case .rewriteFailed(let message): return "文本整理失败：\(message)"
            }
        }
    }
}
