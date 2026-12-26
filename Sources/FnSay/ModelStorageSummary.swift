import SwiftUI

func storageSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

extension ModelStorage.Request {
    var title: String {
        switch action {
        case .remove: return "移除 FnSay 本地副本？"
        case .removeShared: return "删除 Hugging Face 共享缓存？"
        case .cleanDownloads: return "清理下载残留？"
        }
    }

    var button: String {
        switch action {
        case .remove: return "移除本地副本"
        case .removeShared: return "删除共享缓存"
        case .cleanDownloads: return "清理残留"
        }
    }

    var message: String {
        let detail: String
        switch action {
        case .remove(let model):
            detail = "仅删除 \(model.displayName) 的 FnSay 本地文件。共享缓存会保留，如有可用副本，仍可使用此模型。"
        case .removeShared(let model):
            detail = "将删除 \(model.modelID) 的所有共享版本。其他应用也可能使用这些文件，之后可能需要重新下载。不会删除 FnSay 本地副本。"
        case .cleanDownloads:
            detail = "仅删除 FnSay 未完成的下载文件，清理后无法续传。保留已安装的模型和共享缓存。"
        }
        return "\(detail)\n\n预计释放 \(storageSize(bytes))。此操作无法撤销。"
    }
}

struct ModelStorageSummary: View {
    @EnvironmentObject private var manager: LocalModelManager
    let inUse: Set<LocalModelDescriptor>
    let locked: Bool
    @Binding var removal: ModelStorage.Request?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "internaldrive.fill").foregroundStyle(VoiceStyle.accent)
                Text("本地存储").font(.system(size: 16, weight: .bold))
                if let snapshot = manager.storage {
                    Text(storageSize(snapshot.total)).font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(VoiceStyle.accent)
                }
                Spacer()
                if manager.scanningStorage || manager.managingStorage {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        manager.refresh()
                        Task { await manager.refreshStorage() }
                    } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help("重新统计磁盘占用").accessibilityLabel("刷新本地存储")
                }
                Button("清理下载残留") { removal = manager.storage?.request(.cleanDownloads) }
                    .buttonStyle(VoiceButtonStyle(prominent: false, compact: true))
                    .disabled(locked || manager.storage?.request(.cleanDownloads) == nil)
            }
            if let snapshot = manager.storage {
                let used = snapshot.inUse(inUse)
                let other = snapshot.total - used - snapshot.residual
                GeometryReader { proxy in
                    let scale = proxy.size.width / CGFloat(max(1, snapshot.total))
                    HStack(spacing: 0) {
                        VoiceStyle.accent.frame(width: scale * CGFloat(used))
                        Color.teal.frame(width: scale * CGFloat(other))
                        Color.orange.frame(width: scale * CGFloat(snapshot.residual))
                    }
                }
                .frame(height: 8).background(VoiceStyle.lilac).clipShape(Capsule())
                HStack {
                    legend("使用中", bytes: used, color: VoiceStyle.accent)
                    Spacer()
                    legend("其他模型", bytes: other, color: .teal)
                    Spacer()
                    legend("下载残留", bytes: snapshot.residual, color: .orange)
                }
                if manager.states.values.contains(.downloading) {
                    Text("下载中或暂停的模型暂不统计，也不会被清理。").font(.caption).foregroundStyle(VoiceStyle.detail)
                }
            }
            if let error = manager.storageError {
                Text(error).font(.caption).foregroundStyle(VoiceStyle.coral).textSelection(.enabled)
            }
        }
        .padding(18).voiceSurface()
    }

    private func legend(_ title: String, bytes: Int64, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(VoiceStyle.detail)
            Text(storageSize(bytes)).fontWeight(.medium).monospacedDigit()
        }
        .font(.system(size: 12))
    }
}
