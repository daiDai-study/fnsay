import Foundation

enum LocalASRBackend: String, CaseIterable, Identifiable, Hashable {
    case cohereFull
    case cohereNano
    case nemotron35
    case phonon2
    case tinyASR
    case senseVoice
    case mlx4bit
    case mlx8bit
    case mlx06B4bit
    case mlx06B8bit
    case whisperBase
    case whisperEnglish

    var id: String { rawValue }
    var name: String { modelDescriptor.displayName }
    var menuTitle: String { "\(modelDescriptor.variant) · \(modelDescriptor.languageSupport)" }
    var engine: String {
        switch self {
        case .cohereFull, .cohereNano: return "cohere"
        case .nemotron35: return "nemotron"
        case .phonon2: return "phonon2"
        case .tinyASR: return "tinyasr"
        case .senseVoice: return "sensevoice"
        case .whisperBase, .whisperEnglish: return "whisper"
        case .mlx4bit, .mlx8bit, .mlx06B4bit, .mlx06B8bit: return "qwen"
        }
    }
    var recommendation: String {
        switch self {
        case .cohereFull: return "日常推荐 · 中英文口述，约 2.57 GB"
        case .cohereNano: return "约 568 MB · 短句建议手动选语言"
        case .nemotron35: return "约 756 MB · NVIDIA 中英文识别"
        case .phonon2: return "约 350 MB · 英文专用，基于 Parakeet"
        case .tinyASR: return "约 76 MB · 每次识别一种语言，短句建议手动选语言"
        case .senseVoice: return "极速 · 适合短句，英文术语可能不准"
        case .whisperBase: return "轻量 · 约 148 MB，中文可能出现同音字"
        case .whisperEnglish: return "约 148 MB · 口述语言固定为英文"
        case .mlx4bit: return "均衡 · 大模型，降低内存占用"
        case .mlx8bit: return "精度优先 · 推荐中英混说和专业词汇"
        case .mlx06B4bit: return "均衡 · 兼顾速度和准确度"
        case .mlx06B8bit: return "轻量 · 保留更高权重精度"
        }
    }
}

final class QwenModelClient {
    struct Result {
        let text: String
        let language: String
        let seconds: Double
        let audioSeconds: Double?
        let prefetch: String?
        let prefetchPercent: Int?
        let prefetchSeconds: Double?
    }

    private let queue = DispatchQueue(label: "io.github.daidai-study.fnsay.qwen-client")
    private var process: Process?
    private var inputPipe: Pipe?
    private var outputBuffer = Data()
    private var callbacks: [String: (Swift.Result<Result, Error>) -> Void] = [:]
    private var lastError = ""
    private(set) var isReady = false
    private let backend: LocalASRBackend

    init(backend: LocalASRBackend = .mlx8bit) {
        self.backend = backend
    }

    deinit {
        process?.terminate()
    }

    func warmUp() {
        queue.async { [weak self] in self?.startIfNeeded() }
    }

    // Recording hints never carry microphone data or expect a transcription.
    // A fresh worker already warms up at launch; don't queue hints behind it.
    func setRecording(_ active: Bool) {
        guard backend.engine == "cohere" else { return }
        queue.async { [weak self] in
            guard let self, self.isReady, self.callbacks.isEmpty,
                  let input = self.inputPipe?.fileHandleForWriting else { return }
            let hint = "{\"type\":\"recording\",\"active\":\(active)}\n"
            try? input.write(contentsOf: Data(hint.utf8))
        }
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
                try inputPipe.fileHandleForWriting.write(contentsOf: data + Data([0x0A]))
            } catch {
                self.callbacks.removeValue(forKey: id)
                completion(.failure(error))
            }
        }
    }

    private func startIfNeeded() {
        if process?.isRunning == true { return }
        isReady = false
        inputPipe = nil
        outputBuffer.removeAll()
        guard let python = RuntimeLocator.python(environmentName: ".venv-qwen-mlx"),
              let resolvedModelID = LocalModelManager.modelPath(for: backend.modelDescriptor),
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
        process.environment = RuntimeLocator.environment(for: python, merging: [
            "PYTHONUNBUFFERED": "1",
            "PYTHONDONTWRITEBYTECODE": "1",
            "HF_HUB_DISABLE_PROGRESS_BARS": "1",
            "HF_HUB_OFFLINE": "1",
            "FNSAY_ASR_ENGINE": backend.engine,
            "FNSAY_QWEN_MODEL": resolvedModelID,
        ])

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.consume(data) }
        }
        error.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if !data.isEmpty, let message = String(data: data, encoding: .utf8) {
                self?.queue.async {
                    let current = self?.lastError ?? ""
                    self?.lastError = String((current + message).suffix(4000))
                }
            }
        }
        process.terminationHandler = { [weak self] stopped in
            self?.queue.async {
                guard self?.process === stopped else { return }
                self?.inputPipe = nil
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
                    seconds: object["seconds"] as? Double ?? 0,
                    audioSeconds: object["audio_seconds"] as? Double,
                    prefetch: object["prefetch"] as? String,
                    prefetchPercent: object["prefetch_percent"] as? Int,
                    prefetchSeconds: object["prefetch_seconds"] as? Double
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
            case .runtimeUnavailable: return "找不到本地语音模型或运行环境"
            case .runtimeStopped(let detail):
                if let detail, !detail.isEmpty {
                    let lastLine = detail.components(separatedBy: "\n").last ?? detail
                    return "本地语音识别服务已停止：\(lastLine)"
                }
                return "本地语音识别服务已停止"
            case .transcriptionFailed(let message): return "本地转写失败：\(message)"
            }
        }
    }
}
