import Foundation

enum QwenASRBackend: String, CaseIterable, Identifiable, Hashable {
    case mlx4bit
    case mlx8bit
    case mlx06B4bit
    case mlx06B8bit

    var id: String { rawValue }
    var name: String {
        switch self {
        case .mlx4bit: return "Qwen3-ASR-1.7B · MLX 4-bit"
        case .mlx8bit: return "Qwen3-ASR-1.7B · MLX 8-bit"
        case .mlx06B4bit: return "Qwen3-ASR-0.6B · MLX 4-bit"
        case .mlx06B8bit: return "Qwen3-ASR-0.6B · MLX 8-bit"
        }
    }

    var runtime: String { "mlx" }

    var defaultModelID: String {
        switch self {
        case .mlx4bit: return "mlx-community/Qwen3-ASR-1.7B-4bit"
        case .mlx8bit: return "mlx-community/Qwen3-ASR-1.7B-8bit"
        case .mlx06B4bit: return "mlx-community/Qwen3-ASR-0.6B-4bit"
        case .mlx06B8bit: return "mlx-community/Qwen3-ASR-0.6B-8bit"
        }
    }
}

final class QwenModelClient {
    struct Result {
        let text: String
        let language: String
        let seconds: Double
    }

    private let queue = DispatchQueue(label: "org.opentypeless.qwen-client")
    private var process: Process?
    private var inputPipe: Pipe?
    private var outputBuffer = Data()
    private var callbacks: [String: (Swift.Result<Result, Error>) -> Void] = [:]
    private var lastError = ""
    private(set) var isReady = false
    private let backend: QwenASRBackend
    private let modelID: String

    init(backend: QwenASRBackend = .mlx8bit, modelID: String? = nil) {
        self.backend = backend
        self.modelID = modelID
            ?? LocalModelManager.modelPath(for: backend.modelDescriptor)
            ?? backend.defaultModelID
    }

    deinit {
        process?.terminate()
    }

    func warmUp() {
        queue.async { [weak self] in self?.startIfNeeded() }
    }

    func transcribe(audioURL: URL, language: String?, completion: @escaping (Swift.Result<Result, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.startIfNeeded()
            guard let inputPipe = self.inputPipe else {
                completion(.failure(ClientError.runtimeUnavailable))
                return
            }

            let id = UUID().uuidString
            self.callbacks[id] = completion
            var payload: [String: Any] = [
                "type": "transcribe",
                "id": id,
                "audio": audioURL.path,
            ]
            if let language { payload["language"] = language }

            do {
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
        guard let python = RuntimeLocator.python(environmentName: ".venv-qwen-mlx"),
              let script = Bundle.main.url(forResource: "qwen_asr_server", withExtension: "py") else {
            return
        }

        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let error = Pipe()
        lastError = ""
        process.executableURL = python
        process.arguments = [script.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = error
        let resolvedModelID = LocalModelManager.modelPath(for: backend.modelDescriptor) ?? modelID
        process.environment = RuntimeLocator.environment(for: python, merging: [
            "PYTHONUNBUFFERED": "1",
            "PYTHONDONTWRITEBYTECODE": "1",
            "HF_HUB_DISABLE_PROGRESS_BARS": "1",
            "OPEN_TYPELESS_QWEN_BACKEND": backend.runtime,
            "OPEN_TYPELESS_QWEN_MODEL": resolvedModelID,
        ])

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.consume(data) }
        }
        error.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if !data.isEmpty, let message = String(data: data, encoding: .utf8) {
                NSLog("Qwen3-ASR: %@", message)
                self?.queue.async {
                    let current = self?.lastError ?? ""
                    self?.lastError = String((current + message).suffix(4000))
                }
            }
        }
        process.terminationHandler = { [weak self] _ in
            self?.queue.async {
                self?.isReady = false
                let detail = self?.lastError.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self?.failAll(ClientError.runtimeStopped(detail.isEmpty ? nil : detail))
            }
        }

        do {
            try process.run()
            self.process = process
            self.inputPipe = input
        } catch {
            failAll(error)
        }
    }

    private func consume(_ data: Data) {
        outputBuffer.append(data)
        while let newline = outputBuffer.firstIndex(of: 0x0A) {
            let line = outputBuffer[..<newline]
            outputBuffer.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = object["type"] as? String else { continue }

            if type == "ready" {
                isReady = true
                continue
            }
            guard let id = object["id"] as? String,
                  let callback = callbacks.removeValue(forKey: id) else { continue }
            if type == "result" {
                callback(.success(Result(
                    text: object["text"] as? String ?? "",
                    language: object["language"] as? String ?? "",
                    seconds: object["seconds"] as? Double ?? 0
                )))
            } else {
                callback(.failure(ClientError.transcriptionFailed(object["message"] as? String ?? "未知错误")))
            }
        }
    }

    private func failAll(_ error: Error) {
        let pending = callbacks.values
        callbacks.removeAll()
        pending.forEach { $0(.failure(error)) }
    }

    enum ClientError: LocalizedError {
        case runtimeUnavailable
        case runtimeStopped(String?)
        case transcriptionFailed(String)

        var errorDescription: String? {
            switch self {
            case .runtimeUnavailable: return "找不到 Qwen3-ASR 本地运行环境"
            case .runtimeStopped(let detail):
                if let detail, !detail.isEmpty {
                    let lastLine = detail.components(separatedBy: "\n").last ?? detail
                    return "Qwen3-ASR 本地进程已停止：\(lastLine)"
                }
                return "Qwen3-ASR 本地进程已停止"
            case .transcriptionFailed(let message): return "本地转写失败：\(message)"
            }
        }
    }
}
