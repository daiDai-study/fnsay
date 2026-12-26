import SwiftUI
import ApplicationServices
import AVFoundation

struct DictationPermissions: Equatable {
    var microphone: AVAuthorizationStatus
    var accessibility: Bool

    static func current() -> Self {
        Self(microphone: AVCaptureDevice.authorizationStatus(for: .audio),
             accessibility: AXIsProcessTrusted())
    }

    var microphoneBlocked: Bool { microphone == .denied || microphone == .restricted }
    var ready: Bool { microphone == .authorized && accessibility }
}

struct DictationPermissionGuide: View {
    @EnvironmentObject private var model: AppModel
    private var permissions: DictationPermissions { model.permissions }

    var body: some View {
        VStack(spacing: 9) {
            if model.isOnboarding || permissions.microphone != .authorized {
                row("麦克风", symbol: "mic.fill",
                    detail: permissions.microphone == .restricted ? "系统限制了麦克风访问，请联系管理员。" : "用于录制口述语音。",
                    granted: permissions.microphone == .authorized,
                    action: permissions.microphone == .notDetermined ? "允许麦克风" : "开启麦克风",
                    perform: model.requestMicrophone)
                    .disabled(permissions.microphone == .restricted)
            }
            if model.isOnboarding { Divider() }
            if model.isOnboarding || !permissions.accessibility {
                row("辅助功能", symbol: "keyboard",
                    detail: permissions.accessibility ? "用于 Fn 快捷键和自动插入文字。" : "启用后可用 Fn 口述并自动插入文字。列表中找不到 FnSay？点「+」添加。",
                    granted: permissions.accessibility, action: "开启辅助功能", perform: model.requestAccessibility)
                    .help("系统设置 → 隐私与安全性 → 辅助功能。若没有 FnSay，请点「+」添加正在使用的 FnSay。")
            }
        }
        .padding(.vertical, 11).padding(.horizontal, 16)
        .background(permissions.ready ? .white : Color(red: 1, green: 0.975, blue: 0.92), in: shape)
        .overlay(shape.strokeBorder(permissions.ready ? VoiceStyle.hairline : VoiceStyle.amber.opacity(0.25)))
        .frame(maxWidth: 700)
        .padding(.horizontal, 34).padding(.bottom, 8)
    }

    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    private func row(_ name: String, symbol: String, detail: String, granted: Bool,
                     action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(granted ? VoiceStyle.mint : VoiceStyle.amber)
                .font(.system(size: 16, weight: .semibold)).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(granted ? name : "\(name)未开启").font(.system(size: 13, weight: .bold))
                Text(detail).font(.system(size: 12)).foregroundStyle(VoiceStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Label("已授权", systemImage: "checkmark.circle.fill").foregroundStyle(VoiceStyle.mint)
                    .font(.system(size: 12, weight: .semibold))
            } else {
                Button(action, action: perform).buttonStyle(VoiceButtonStyle(compact: true))
                    .disabled(model.isBusy).fixedSize()
            }
        }
    }
}

@MainActor
extension AppModel {
    func requestMicrophone() {
        refreshPermissions()
        switch permissions.microphone {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor in self?.refreshPermissions() }
            }
        case .denied:
            openPrivacySettings("Microphone")
        default: break
        }
    }

    func requestAccessibility() {
        refreshPermissions()
        guard !permissions.accessibility else { return }
        openPrivacySettings("Accessibility")
    }

    private func openPrivacySettings(_ pane: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!
        if !NSWorkspace.shared.open(url) {
            let name = pane == "Accessibility" ? "辅助功能" : "麦克风"
            let alert = NSAlert()
            alert.messageText = "请在系统设置中开启\(name)"
            alert.informativeText = "前往「隐私与安全性」→「\(name)」，允许 FnSay。"
            alert.runModal()
        }
    }
}
