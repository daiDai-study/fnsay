import AppKit
import SwiftUI

@MainActor
final class RecorderPanelController: NSWindowController {
    init(model: AppModel) {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: RecorderOverlayView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: RecorderOverlayView().environmentObject(model))
        // The panel has a fixed size. Do not resize its window during attachment.
        host.sizingOptions = []
        panel.contentView = host
        super.init(window: panel)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    func show() {
        guard let panel = window, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2, y: visible.minY + 54))
        panel.orderFrontRegardless()
    }
    func hide() { window?.orderOut(nil) }
}

struct RecorderOverlayView: View {
    static let size = NSSize(width: 360, height: 62)
    @EnvironmentObject private var model: AppModel
    private let mint = Color(red: 0.45, green: 0.99, blue: 0.86)
    private var title: String {
        if model.translationFailed { return "翻译未完成，未粘贴" }
        if model.isRecording { return model.dictationLanguage?.name ?? "正在口述" }
        return model.actionTitle
    }
    private var hint: String {
        if model.translationFailed { return "原文已保留，可在主窗口查看" }
        if model.isRecording {
            return model.shortcutAvailable ? "\(model.services.outputMode.name) · 再按 Fn 结束" : "点击右侧对勾结束口述"
        }
        if !model.permissions.accessibility { return "未开启辅助功能，完成后可复制文字" }
        return model.insertionTarget == nil ? "结果将在窗口中显示" : "完成后粘贴到原应用"
    }
    var body: some View {
        Group {
            if let reason = model.insertionHint {
                insertionNotice(reason)
            } else {
                recordingControls
            }
        }
        .padding(.horizontal, 15).frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [VoiceStyle.ink, Color(red: 0.25, green: 0.16, blue: 0.64)],
                                   startPoint: .leading, endPoint: .trailing))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func insertionNotice(_ reason: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 3) {
                Text("未插入到 \(model.targetName)").font(.system(size: 13, weight: .bold))
                Text(reason).font(.system(size: 11)).foregroundStyle(.white.opacity(0.9))
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if !model.permissions.accessibility {
                Button("去授权") { model.requestAccessibility() }
                    .accessibilityLabel("开启辅助功能")
            } else if model.canRetry {
                Button("重试") { model.insertOutput() }
                    .accessibilityLabel("重试插入到 \(model.targetName)")
            }
            Button("复制") { model.copyOutput() }
                .tint(mint).disabled(model.output.isEmpty)
                .accessibilityLabel("复制口述结果")
            Button { model.dismissPanel() } label: { Image(systemName: "xmark") }
                .buttonStyle(OverlayButtonStyle(tint: .white.opacity(0.18)))
                .help("关闭提示，保留文字").accessibilityLabel("关闭提示，保留文字")
        }
        .buttonStyle(.bordered).controlSize(.small)
    }

    private var recordingControls: some View {
        HStack(spacing: 12) {
            if model.translationFailed {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow).frame(width: 28, height: 28)
            } else if !model.isRecording { ProgressView().controlSize(.small).frame(width: 28, height: 28) }
            else { WaveformBars().frame(width: 38, height: 30) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 13, weight: .bold))
                    if model.isRecording {
                        Text(model.recordingSince, style: .timer).monospacedDigit().font(.callout).foregroundStyle(mint)
                    }
                }
                Text(hint)
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.82)).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if model.stage != .inserting && !model.translationFailed {
                Button { model.cancelRecording() } label: { Image(systemName: "xmark") }
                    .buttonStyle(OverlayButtonStyle(tint: .white.opacity(0.18))).help("取消口述").accessibilityLabel("取消口述")
            }
            if model.isRecording {
                Button { model.confirmRecording() } label: { Image(systemName: "checkmark").foregroundStyle(VoiceStyle.ink) }
                    .buttonStyle(OverlayButtonStyle(tint: mint)).help("完成口述").accessibilityLabel("完成口述")
            } else if model.stage == .shaping {
                Button("用原文") { model.useTranscript() }.buttonStyle(VoiceButtonStyle(prominent: false, compact: true))
                    .help("跳过后续处理，直接使用转写文字")
            }
        }
    }
}

private struct WaveformBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let colors: [Color] = [.cyan, .cyan, .mint, .white, .white, .pink, .pink]
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<7, id: \.self) { index in
                    let height = 7 + abs(sin(time * 5.5 + Double(index) * 0.75)) * 19
                    Capsule().fill(colors[index]).frame(width: 3, height: height)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct OverlayButtonStyle: ButtonStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .bold)).frame(width: 32, height: 32)
            .background(tint.opacity(configuration.isPressed ? 0.55 : 1)).clipShape(Circle())
    }
}
