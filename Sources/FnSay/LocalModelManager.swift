import Foundation

enum ModelDownloadSource: String, CaseIterable, Identifiable {
    case automatic
    case huggingFace
    case modelScope

    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: return "自动选择"
        case .huggingFace: return "Hugging Face"
        case .modelScope: return "ModelScope"
        }
    }

    var detail: String {
        switch self {
        case .automatic: return "根据当前网络选择更快的来源"
        case .huggingFace: return "国际网络较稳定时使用"
        case .modelScope: return "中国大陆网络通常更快"
        }
    }
}

enum LocalModelDescriptor: String, CaseIterable, Identifiable {
    case cohereFull
    case spokenly
    case cohereNano
    case nemotron35
    case phonon2
    case tinyASR
    case qwenMLX4Bit
    case qwenMLX8Bit
    case qwen06BMLX4Bit
    case qwen06BMLX8Bit
    case senseVoice
    case whisperBase
    case whisperEnglish
    case spark

    var id: String { rawValue }
    var modelID: String {
        switch self {
        case .cohereFull: return "mlx-community/cohere-transcribe-2.0-8bit"
        case .spokenly: return "cserb/Spokenly-Cleanup-1-MLX-8bit"
        case .cohereNano: return "mlx-community/cohere-transcribe-2.0-nano-8bit"
        case .nemotron35: return "mlx-community/nemotron-3.5-asr-streaming-0.6b-8bit"
        case .phonon2: return "mlx-community/Phonon-2"
        case .tinyASR: return "TelegramMessenger/TinyASR"
        case .qwenMLX4Bit: return "mlx-community/Qwen3-ASR-1.7B-4bit"
        case .qwenMLX8Bit: return "mlx-community/Qwen3-ASR-1.7B-8bit"
        case .qwen06BMLX4Bit: return "mlx-community/Qwen3-ASR-0.6B-4bit"
        case .qwen06BMLX8Bit: return "mlx-community/Qwen3-ASR-0.6B-8bit"
        case .senseVoice: return "mlx-community/SenseVoiceSmall"
        case .whisperBase: return "mlx-community/whisper-base-asr-fp16"
        case .whisperEnglish: return "mlx-community/whisper-base.en-asr-fp16"
        case .spark: return "XHToken/Spark-X2.5-1.7B"
        }
    }

    var modelScopeID: String { modelID }
    var displayName: String {
        switch self {
        case .cohereFull, .cohereNano: return "\(variant) · 8-bit"
        case .spokenly: return "\(variant) · 运行时 4-bit"
        case .nemotron35: return "Nemotron 3.5 ASR 0.6B · 8-bit"
        case .phonon2: return "Phonon-2 · MLX"
        case .tinyASR: return "TinyASR · INT4"
        case .qwenMLX4Bit: return "Qwen3-ASR-1.7B · MLX 4-bit"
        case .qwenMLX8Bit: return "Qwen3-ASR-1.7B · MLX 8-bit"
        case .qwen06BMLX4Bit: return "Qwen3-ASR-0.6B · MLX 4-bit"
        case .qwen06BMLX8Bit: return "Qwen3-ASR-0.6B · MLX 8-bit"
        case .senseVoice: return "SenseVoice Small · MLX"
        case .whisperBase: return "Whisper Base · FP16"
        case .whisperEnglish: return "Whisper Base.en · FP16"
        case .spark: return "Spark-X2.5-1.7B"
        }
    }
    var variant: String {
        switch self {
        case .cohereFull: return "Cohere Transcribe 2 完整版"
        case .spokenly: return "Spokenly Cleanup 1 0.6B"
        case .cohereNano: return "Cohere Transcribe 2 Nano"
        case .nemotron35: return "Nemotron 3.5 ASR 0.6B"
        case .phonon2: return "Phonon-2"
        case .tinyASR: return "TinyASR"
        case .qwenMLX4Bit: return "Qwen3-ASR-1.7B · 4-bit"
        case .qwenMLX8Bit: return "Qwen3-ASR-1.7B · 8-bit"
        case .qwen06BMLX4Bit: return "Qwen3-ASR-0.6B · 4-bit"
        case .qwen06BMLX8Bit: return "Qwen3-ASR-0.6B · 8-bit"
        case .senseVoice: return "SenseVoice Small"
        case .whisperBase: return "Whisper Base"
        case .whisperEnglish: return "Whisper Base.en"
        case .spark: return "Spark-X2.5-1.7B"
        }
    }
    var isTextModel: Bool { self == .spokenly || self == .spark }
    var environmentName: String {
        isTextModel ? ".venv-spark" : ".venv-qwen-mlx"
    }
    var englishOnly: Bool { self == .whisperEnglish || self == .phonon2 }
    var languageSupport: String {
        if self == .spokenly { return "中英文整理" }
        if self == .spark { return "整理与翻译" }
        return englishOnly ? "仅英文" : "中英文"
    }
}

private struct LocalModelManifest: Codable {
    let modelID: String
    let source: String
    let path: String
}

@MainActor
final class LocalModelManager: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading
        case downloaded
        case failed(String)
    }

    @Published private(set) var states: [LocalModelDescriptor: State] = [:]
    @Published private(set) var downloadProgress: [LocalModelDescriptor: Double] = [:]
    @Published private(set) var downloadBytes: [LocalModelDescriptor: Int64] = [:]
    @Published private(set) var downloadSpeed: [LocalModelDescriptor: Double] = [:]
    @Published private(set) var pausedModels: Set<LocalModelDescriptor> = []
    @Published private(set) var activeDownloadSources: [LocalModelDescriptor: ModelDownloadSource] = [:]
    @Published private(set) var sourceSelectionDetails: [LocalModelDescriptor: String] = [:]
    @Published private(set) var storage: ModelStorage.Snapshot?
    @Published private(set) var scanningStorage = false
    @Published private(set) var managingStorage = false
    @Published private(set) var storageError: String?
    private var scanID = UUID()
    @Published var downloadSource: ModelDownloadSource {
        didSet { UserDefaults.standard.set(downloadSource.rawValue, forKey: SettingsKeys.modelDownloadSource) }
    }
    private var processes: [LocalModelDescriptor: Process] = [:]
    var downloadingModels: Set<LocalModelDescriptor> { Set(processes.keys) }
    private var outputBuffers: [LocalModelDescriptor: Data] = [:]
    private var cancelledModels: Set<LocalModelDescriptor> = []
    var onAvailabilityChange: (() -> Void)?

    init() {
        downloadSource = ModelDownloadSource(
            rawValue: UserDefaults.standard.string(forKey: SettingsKeys.modelDownloadSource) ?? "automatic"
        ) ?? .automatic
        refresh()
    }

    func state(for model: LocalModelDescriptor) -> State {
        states[model] ?? (Self.isDownloaded(model) ? .downloaded : .notDownloaded)
    }

    func refresh() {
        for model in LocalModelDescriptor.allCases where processes[model] == nil {
            states[model] = Self.isDownloaded(model) ? .downloaded : .notDownloaded
        }
    }

    func download(_ model: LocalModelDescriptor) {
        download(model, source: downloadSource)
    }

    func download(_ model: LocalModelDescriptor, source: ModelDownloadSource) {
        guard !managingStorage, processes[model] == nil else { return }
        guard let python = RuntimeLocator.python(environmentName: model.environmentName),
              let script = Bundle.main.url(forResource: "download_model", withExtension: "py") else {
            states[model] = .failed("找不到模型下载运行环境")
            return
        }

        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = python
        let destination = Self.modelRoot(for: model)
        do {
            try ModelStorage.prepareDownload(at: destination)
        } catch {
            states[model] = .failed(error.localizedDescription)
            return
        }
        process.arguments = [script.path, model.modelID, model.modelScopeID, source.rawValue, destination.path, model.rawValue]
        process.standardOutput = output
        process.standardError = error
        process.environment = RuntimeLocator.environment(for: python, merging: [
            "PYTHONUNBUFFERED": "1",
            "PYTHONDONTWRITEBYTECODE": "1",
        ])
        states[model] = .downloading
        downloadProgress[model] = nil
        downloadBytes[model] = 0
        downloadSpeed[model] = 0
        activeDownloadSources[model] = nil
        sourceSelectionDetails[model] = nil
        pausedModels.remove(model)
        cancelledModels.remove(model)
        outputBuffers[model] = Data()
        processes[model] = process
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consumeDownloadOutput(data, for: model) }
        }
        process.terminationHandler = { [weak self] process in
            let errorData = error.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: errorData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                guard let self else { return }
                self.processes[model] = nil
                let wasCancelled = self.cancelledModels.remove(model) != nil
                self.pausedModels.remove(model)
                output.fileHandleForReading.readabilityHandler = nil
                self.outputBuffers[model] = nil
                self.downloadProgress[model] = nil
                self.downloadBytes[model] = nil
                self.downloadSpeed[model] = nil
                self.activeDownloadSources[model] = nil
                self.sourceSelectionDetails[model] = nil
                if wasCancelled {
                    self.states[model] = .notDownloaded
                } else if process.terminationStatus == 0, Self.isDownloaded(model) {
                    self.states[model] = .downloaded
                    self.onAvailabilityChange?()
                } else {
                    self.states[model] = .failed(message?.components(separatedBy: "\n").last ?? "下载失败")
                }
            }
        }
        do {
            try process.run()
        } catch {
            processes[model] = nil
            pausedModels.remove(model)
            cancelledModels.remove(model)
            output.fileHandleForReading.readabilityHandler = nil
            outputBuffers[model] = nil
            downloadProgress[model] = nil
            downloadBytes[model] = nil
            downloadSpeed[model] = nil
            activeDownloadSources[model] = nil
            sourceSelectionDetails[model] = nil
            states[model] = .failed(error.localizedDescription)
        }
    }

    func togglePause(_ model: LocalModelDescriptor) {
        guard let process = processes[model], process.isRunning else { return }
        if pausedModels.contains(model) {
            process.resume()
            pausedModels.remove(model)
        } else {
            process.suspend()
            pausedModels.insert(model)
        }
    }

    func cancel(_ model: LocalModelDescriptor) {
        guard let process = processes[model] else { return }
        if pausedModels.contains(model) { process.resume() }
        cancelledModels.insert(model)
        process.terminate()
    }

    private func consumeDownloadOutput(_ data: Data, for model: LocalModelDescriptor) {
        outputBuffers[model, default: Data()].append(data)
        while let newline = outputBuffers[model]?.firstIndex(of: 0x0A) {
            guard let line = outputBuffers[model]?.prefix(upTo: newline) else { return }
            outputBuffers[model]?.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let event = object["event"] as? String else { continue }
            if event == "start", let rawSource = object["source"] as? String,
               let source = ModelDownloadSource(rawValue: rawSource) {
                activeDownloadSources[model] = source
                if let hf = object["huggingFaceLatencyMs"] as? NSNumber,
                   let ms = object["modelScopeLatencyMs"] as? NSNumber {
                    sourceSelectionDetails[model] = "自动测速：Hugging Face \(hf.intValue) ms · ModelScope \(ms.intValue) ms"
                } else {
                    sourceSelectionDetails[model] = "使用 \(source.name)"
                }
                continue
            }
            guard event == "progress" else { continue }
            if let bytes = object["bytes"] as? NSNumber {
                downloadBytes[model] = bytes.int64Value
            }
            if let speed = object["speed"] as? NSNumber {
                downloadSpeed[model] = speed.doubleValue
            }
            if let percent = object["percent"] as? NSNumber {
                downloadProgress[model] = min(1, max(0, percent.doubleValue / 100))
            }
        }
    }

    private nonisolated static var locations: ModelStorage {
        ModelStorage(appRoot: modelCacheRoot(), hubRoot: huggingFaceCacheRoot())
    }

    func refreshStorage() async {
        guard !managingStorage else { return }
        let id = UUID()
        scanID = id
        scanningStorage = true
        let downloading = downloadingModels
        let result = await Task.detached(priority: .utility) {
            Result { try Self.locations.scan(downloading: downloading) }
        }.value
        guard scanID == id else { return }
        scanningStorage = false
        do {
            storage = try result.get()
            storageError = nil
        } catch {
            storage = nil
            storageError = "无法统计存储：\(error.localizedDescription)"
        }
    }

    func perform(_ request: ModelStorage.Request, inUse: Set<LocalModelDescriptor>) async {
        guard !managingStorage, !scanningStorage else { return }
        managingStorage = true
        let downloading = downloadingModels
        let result = await Task.detached(priority: .userInitiated) {
            Result { try Self.locations.apply(request, inUse: inUse, downloading: downloading) }
        }.value
        managingStorage = false
        refresh()
        onAvailabilityChange?()
        await refreshStorage()
        if case .failure(let error) = result {
            storageError = "未能完成清理：\(error.localizedDescription)"
        }
    }

    nonisolated static func isDownloaded(_ model: LocalModelDescriptor) -> Bool {
        modelPath(for: model) != nil
    }

    nonisolated static func modelPath(for model: LocalModelDescriptor) -> String? {
        let manifestURL = modelRoot(for: model).appendingPathComponent("model-manifest.json")
        if let data = try? Data(contentsOf: manifestURL),
           let manifest = try? JSONDecoder().decode(LocalModelManifest.self, from: data),
           manifest.modelID == model.modelID {
            let directory = URL(fileURLWithPath: manifest.path)
            if model == .tinyASR {
                return hasTinyASRFiles(at: directory) ? manifest.path : nil
            }
            if hasModelFiles(at: directory) { return manifest.path }
        }

        // TinyASR's Hub snapshots can contain unrelated training checkpoints.
        // Both of these models require the verified files from our downloader.
        guard model != .spokenly, model != .tinyASR else { return nil }
        // Keep recognizing older Hugging Face cache entries created by previous builds.
        let modelRoot = locations.directory(model, shared: true).appendingPathComponent("snapshots")
        guard let snapshots = try? FileManager.default.contentsOfDirectory(
            at: modelRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }
        return snapshots.first(where: { hasModelFiles(at: $0) })?.path
    }

    nonisolated static func modelSource(for model: LocalModelDescriptor) -> ModelDownloadSource? {
        let manifestURL = modelRoot(for: model).appendingPathComponent("model-manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(LocalModelManifest.self, from: data) else { return nil }
        return ModelDownloadSource(rawValue: manifest.source)
    }

    nonisolated static func modelRoot(for model: LocalModelDescriptor) -> URL {
        locations.directory(model)
    }

    nonisolated static func modelCacheRoot(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let explicit = RuntimeLocator.override("MODEL_CACHE", in: environment) {
            return URL(fileURLWithPath: explicit, isDirectory: true)
        }
        // Existing manifests contain absolute paths. Reuse that cache in place.
        let current = home.appendingPathComponent(".cache/fnsay/models", isDirectory: true)
        let legacy = home.appendingPathComponent(".cache/open-typeless/models", isDirectory: true)
        if !FileManager.default.fileExists(atPath: current.path),
           FileManager.default.fileExists(atPath: legacy.path) { return legacy }
        return current
    }

    nonisolated static func hasTinyASRFiles(at directory: URL) -> Bool {
        // Cheap completeness check on the main thread. The downloader verifies SHA-256.
        let sizes = [
            "zh.tzf": 49_852_403, "en-ru-uk.tzf": 38_257_705,
            "tinylid.bin": 4_443_098, "silero_vad.onnx": 2_204_103,
        ]
        return sizes.allSatisfy { name, size in
            let url = directory.appendingPathComponent(name)
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            return values?.isRegularFile == true && values?.fileSize == size
        }
    }

    private nonisolated static func hasModelFiles(at directory: URL) -> Bool {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return false }
        if files.contains(where: { $0.resolvingSymlinksInPath().pathExtension.lowercased() == "incomplete" }) {
            return false
        }
        let names = files.map { $0.lastPathComponent.lowercased() }
        let hasConfig = names.contains { $0 == "config.json" || $0 == "preprocessor_config.json" }
        let hasWeights = names.contains {
            $0.hasSuffix(".safetensors") || $0.hasSuffix(".bin") || $0.hasSuffix(".npz") || $0.hasSuffix(".gguf")
        }
        if hasConfig && hasWeights { return true }
        return files.contains { $0.hasDirectoryPath && hasModelFiles(at: $0) }
    }

    private nonisolated static func huggingFaceCacheRoot() -> URL {
        let environment = ProcessInfo.processInfo.environment
        if let explicit = environment["HF_HUB_CACHE"], !explicit.isEmpty {
            return URL(fileURLWithPath: explicit)
        }
        if let home = environment["HF_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home).appendingPathComponent("hub")
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/huggingface/hub")
    }

}
