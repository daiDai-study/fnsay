import Foundation

extension Checks {
    static func checkModelStorage() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("fnsay-cache-test-\(UUID())", isDirectory: true)
        try files.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: base) }
        let storage = ModelStorage(appRoot: base.appendingPathComponent("app"), hubRoot: base.appendingPathComponent("hub"))
        func write(_ dir: URL, _ path: String) throws -> URL {
            let url = dir.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 17, count: 16384).write(to: url)
            return url
        }
        func exists(_ url: URL) -> Bool { files.fileExists(atPath: url.path) }
        let tiny = base.appendingPathComponent("tinyASR")
        _ = try write(tiny, "config.json")
        _ = try write(tiny, "model.safetensors")
        precondition(!LocalModelManager.hasTinyASRFiles(at: tiny))
        for (name, size) in [("zh.tzf", 49_852_403), ("en-ru-uk.tzf", 38_257_705),
                             ("tinylid.bin", 4_443_098), ("silero_vad.onnx", 2_204_103)] {
            let file = try FileHandle(forWritingTo: write(tiny, name))
            precondition(!LocalModelManager.hasTinyASRFiles(at: tiny))
            try file.truncate(atOffset: UInt64(size))
            try file.close()
        }
        precondition(LocalModelManager.hasTinyASRFiles(at: tiny))
        let active = Set(ServiceSettings().requiredModels)
        precondition(active == [.cohereFull, .spokenly])
        var remote = ServiceSettings()
        remote.selectedASRProvider = .openAICompatible
        remote.outputMode = .original
        precondition(remote.requiredModels.isEmpty)
        let app = storage.directory(.cohereFull)
        let installed = try write(app, "model.safetensors")
        let manifest = try write(app, "model-manifest.json")
        let leftover = try write(app, ".cache/huggingface/download/a.incomplete")
        let unrelatedPartial = try write(app, "notes.incomplete")
        try ModelStorage.prepareDownload(at: app)
        precondition(!exists(app.appendingPathComponent(".fnsay-partial")))
        let hub = storage.directory(.cohereFull, shared: true)
        let blob = try write(hub, "blobs/weight")
        let unrelated = try write(storage.hubRoot, "models--unrelated/blobs/file")
        let snapshot = hub.appendingPathComponent("snapshots/main", isDirectory: true)
        try files.createDirectory(at: snapshot, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: snapshot.appendingPathComponent("weights"), withDestinationURL: blob)
        try files.linkItem(at: blob, to: snapshot.appendingPathComponent("hardlink"))
        let external = try write(base, "outside/safe.incomplete")
        try files.createSymbolicLink(at: app.appendingPathComponent("link"), withDestinationURL: external.deletingLastPathComponent())
        try files.createSymbolicLink(at: storage.directory(.whisperBase), withDestinationURL: external.deletingLastPathComponent())
        let partial = storage.directory(.spark)
        try ModelStorage.prepareDownload(at: partial)
        let shard = try write(partial, "models/partial-shard.safetensors")
        let pending = try write(partial, "models/next.incomplete")
        let oldFolder = storage.directory(.qwenMLX8Bit)
        let oldShard = try write(oldFolder, "models/old/snapshots/main/weights.incomplete")
        let oldWeights = try write(oldFolder, "models/old/snapshots/main/weights.bin")
        let paused = try storage.scan(downloading: [.spark])
        precondition(paused[.spark].total == 0 && paused[.whisperBase].total == 0)
        precondition(paused.request(.remove(.qwenMLX8Bit)) == nil)
        precondition(paused[.cohereFull].shared!.bytes == paused[.cohereFull].residual && paused.residual > 0)
        precondition(paused.inUse(active) + paused[.cohereFull].residual + paused[.qwenMLX8Bit].total == paused.total)
        let initial = try storage.scan()
        precondition(initial[.spark].total == initial[.spark].residual && initial.residual > paused.residual)
        let cleanup = initial.request(.cleanDownloads)!
        do {
            try storage.apply(cleanup, inUse: active, downloading: [.spark])
            preconditionFailure("A download started after confirmation")
        } catch ModelStorage.StorageError.changed {}
        try storage.apply(paused.request(.cleanDownloads)!, inUse: active, downloading: [.spark])
        precondition(!exists(leftover) && exists(installed) && exists(manifest) && exists(shard) && exists(pending))
        precondition(!exists(oldShard) && exists(oldWeights) && exists(unrelatedPartial))
        let refreshed = try storage.scan()
        try storage.apply(refreshed.request(.cleanDownloads)!, inUse: active, downloading: [])
        precondition(!exists(partial) && exists(external))
        let remaining = try storage.scan()
        precondition(remaining.residual == 0 && remaining.total == initial.total - cleanup.bytes)
        for action in [ModelStorage.Action.remove(.cohereFull), .removeShared(.cohereFull)] {
            do {
                try storage.apply(remaining.request(action)!, inUse: active, downloading: [])
                preconditionFailure("Configured model should be protected")
            } catch ModelStorage.StorageError.protectedModel {}
        }
        try storage.apply(remaining.request(.remove(.cohereFull))!, inUse: [], downloading: [])
        precondition(!exists(app) && exists(blob) && exists(unrelated) && exists(external))
        let shared = try storage.scan()
        precondition(shared.request(.remove(.cohereFull)) == nil)
        try storage.apply(shared.request(.removeShared(.cohereFull))!, inUse: [], downloading: [])
        precondition(!exists(hub) && exists(unrelated) && exists(external))
        try ModelStorage.prepareDownload(at: partial)
        let finished = try write(partial, "model.safetensors")
        let stale = try storage.scan().request(.cleanDownloads)!
        _ = try write(partial, "model-manifest.json")
        do {
            try storage.apply(stale, inUse: [], downloading: [])
            preconditionFailure("Download completed after confirmation")
        } catch ModelStorage.StorageError.changed {}
        precondition(exists(finished))
        print("Passed: isolated disk accounting, partial downloads, active models, shared caches, symlinks")
    }
}
