import Foundation

final class LocalTextModelClient {
    let variant: LocalTextModel
    init(variant: LocalTextModel) { self.variant = variant }
    deinit { process?.terminate() }
    private let queue = DispatchQueue(label: "io.github.daidai-study.fnsay.text-client")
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
                try inputPipe.fileHandleForWriting.write(contentsOf: data + Data([0x0A]))
            } catch {
                self.callbacks.removeValue(forKey: id)
                completion(.failure(error))
            }
        }
    }

    private func startIfNeeded() {
        if process?.isRunning == true { return }
        inputPipe = nil
        outputBuffer.removeAll()
        let descriptor = variant.descriptor
        let worker = variant == .spokenly ? "spokenly_cleanup_server" : "spark_llm_server"
        guard let python = RuntimeLocator.python(environmentName: descriptor.environmentName),
              let modelPath = LocalModelManager.modelPath(for: descriptor),
              let script = Bundle.main.url(forResource: worker, withExtension: "py") else { return }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = python
        process.arguments = [script.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = error
        var environment = [
            "PYTHONUNBUFFERED": "1",
            "PYTHONDONTWRITEBYTECODE": "1",
            "HF_HUB_OFFLINE": "1",
        ]
        switch variant {
        case .spokenly:
            environment["FNSAY_SPOKENLY_MODEL"] = modelPath
        case .spark(let precision):
            environment["FNSAY_SPARK_MODEL"] = modelPath
            environment["FNSAY_SPARK_BITS"] = precision == .sparkFast ? "4" : "16"
        }
        process.environment = RuntimeLocator.environment(for: python, merging: environment)
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.consume(data) }
        }
        // Exceptions from tokenizers can contain private transcripts.
        error.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }
        process.terminationHandler = { [weak self] stopped in
            self?.queue.async {
                guard self?.process === stopped else { return }
                self?.inputPipe = nil
                self?.failAll(ClientError.runtimeStopped)
            }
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
            case .runtimeUnavailable: return "找不到本地语言模型或运行环境"
            case .runtimeStopped: return "本地语言模型进程已停止"
            case .rewriteFailed(let message): return "文本整理失败：\(message)"
            }
        }
    }
}
