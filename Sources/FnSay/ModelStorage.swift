import Foundation

/// Disk accounting only inspects known cache directories, never a path from a manifest.
struct ModelStorage {
    typealias Model = LocalModelDescriptor
    let appRoot: URL
    let hubRoot: URL

    enum Action: Equatable {
        case remove(Model)
        case removeShared(Model)
        case cleanDownloads
    }

    struct Item: Equatable {
        let url: URL
        fileprivate let id: FileID
        let bytes: Int64
    }

    struct Entry {
        var app: Item?
        var shared: Item?
        var hasManifest = false
        var leftovers: [Item] = []
        var total: Int64 { (app?.bytes ?? 0) + (shared?.bytes ?? 0) }
        var residual: Int64 { leftovers.reduce(0) { $0 + $1.bytes } }
    }

    struct Snapshot {
        var entries: [Model: Entry] = [:]
        subscript(_ model: Model) -> Entry { entries[model] ?? Entry() }
        var total: Int64 { entries.values.reduce(0) { $0 + $1.total } }
        var residual: Int64 { entries.values.reduce(0) { $0 + $1.residual } }

        func inUse(_ models: Set<Model>) -> Int64 {
            models.reduce(0) { $0 + self[$1].total - self[$1].residual }
        }

        func request(_ action: Action) -> Request? {
            let targets: [Item]
            switch action {
            case .remove(let model):
                guard self[model].hasManifest, let app = self[model].app else { return nil }
                targets = [app]
            case .removeShared(let model): targets = [self[model].shared].compactMap { $0 }
            case .cleanDownloads: targets = Model.allCases.flatMap { self[$0].leftovers }
            }
            return targets.isEmpty ? nil : Request(action: action, items: targets)
        }
    }

    struct Request: Equatable {
        let action: Action
        fileprivate let items: [Item]
        var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    }

    enum StorageError: LocalizedError {
        case protectedModel, changed, unsafePath
        var errorDescription: String? {
            switch self {
            case .protectedModel: return "模型正在使用，请先切换服务并保存。"
            case .changed: return "缓存已变化，请刷新后重新确认。"
            case .unsafePath: return "缓存目录重叠或包含不安全的链接，已停止操作。"
            }
        }
    }

    func directory(_ model: Model, shared: Bool = false) -> URL {
        if shared {
            let name = model.modelID.replacingOccurrences(of: "/", with: "--")
            return hubRoot.appendingPathComponent("models--\(name)", isDirectory: true)
        }
        return appRoot.appendingPathComponent(model.rawValue, isDirectory: true)
    }

    private static let marker = ".fnsay-partial"

    /// Only claim a whole interrupted directory if FnSay created it empty.
    static func prepareDownload(at destination: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        guard try metadata(destination)?.isDirectory == true else { throw StorageError.unsafePath }
        if try files.contentsOfDirectory(atPath: destination.path).isEmpty {
            try Data().write(to: destination.appendingPathComponent(marker), options: .withoutOverwriting)
        }
    }

    fileprivate struct FileID: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    private struct Metadata {
        let id: FileID
        let isDirectory: Bool
        let bytes: Int64
    }

    private static func metadata(_ url: URL) throws -> Metadata? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let type = info.st_mode & S_IFMT
        guard type == S_IFDIR || type == S_IFREG else { return nil }
        return Metadata(id: FileID(device: info.st_dev, inode: info.st_ino),
                        isDirectory: type == S_IFDIR, bytes: info.st_blocks * 512)
    }

    func scan(downloading: Set<Model> = []) throws -> Snapshot {
        var snapshot = Snapshot()
        var seen = Set<FileID>()
        let files = FileManager.default
        let app = appRoot.resolvingSymlinksInPath()
        let hub = hubRoot.resolvingSymlinksInPath()
        for model in Model.allCases where !downloading.contains(model) {
            var entry = Entry()
            for shared in [false, true] {
                let root = (shared ? hub : app).appendingPathComponent(
                    directory(model, shared: shared).lastPathComponent, isDirectory: true)
                guard let folder = try Self.metadata(root), folder.isDirectory else { continue }
                let other = shared ? app : hub
                guard !(other.path + "/").hasPrefix(root.path + "/") else { throw StorageError.unsafePath }
                // Hub probes alone can create refs/main without caching any model data.
                if shared && !["blobs", "snapshots"].contains(where: {
                    files.fileExists(atPath: root.appendingPathComponent($0).path)
                }) { continue }
                var failure: Error?
                guard let contents = files.enumerator(at: root, includingPropertiesForKeys: [],
                                                      errorHandler: { _, error in failure = error; return false })
                else { throw CocoaError(.fileReadUnknown) }
                var bytes: Int64 = 0
                for case let url as URL in contents {
                    guard let file = try Self.metadata(url), !file.isDirectory else { continue }
                    // Count allocated blocks once, not the logical size of sparse files or links.
                    let size = seen.insert(file.id).inserted ? file.bytes : 0
                    bytes += size
                    if !shared && url.pathExtension == "incomplete" {
                        let path = url.standardizedFileURL
                        let relative = path.path.dropFirst(root.path.count + 1)
                        if relative.hasPrefix(".cache/huggingface/download/") || relative.hasPrefix("models/") {
                            entry.leftovers.append(Item(url: path, id: file.id, bytes: size))
                        }
                    }
                }
                if let failure { throw failure }
                let item = Item(url: root, id: folder.id, bytes: bytes)
                if shared {
                    entry.shared = item
                } else {
                    entry.app = item
                    entry.hasManifest = files.fileExists(atPath: root.appendingPathComponent("model-manifest.json").path)
                    if !entry.hasManifest, try Self.metadata(root.appendingPathComponent(Self.marker))?.isDirectory == false {
                        entry.leftovers = [item]
                    } else {
                        entry.leftovers.sort { $0.url.path < $1.url.path }
                    }
                }
            }
            snapshot.entries[model] = entry
        }
        return snapshot
    }

    func apply(_ request: Request, inUse: Set<Model>, downloading: Set<Model>) throws {
        switch request.action {
        case .remove(let model), .removeShared(let model):
            guard !inUse.contains(model) else { throw StorageError.protectedModel }
        case .cleanDownloads: break
        }
        // Rebuild the plan after the confirmation dialog. Never act on stale paths.
        let current = try scan(downloading: downloading)
        guard let verified = current.request(request.action), verified == request else { throw StorageError.changed }
        for item in verified.items {
            guard item.url.resolvingSymlinksInPath().path == item.url.standardizedFileURL.path,
                  try Self.metadata(item.url)?.id == item.id else { throw StorageError.unsafePath }
            try FileManager.default.removeItem(at: item.url)
        }
    }
}
