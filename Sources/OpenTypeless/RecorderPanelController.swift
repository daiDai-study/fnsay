import AppKit
import SwiftUI

@MainActor
final class RecorderPanelController: NSWindowController {
    init(model: AppModel) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 68), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: RecorderOverlayView().environmentObject(model))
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

private struct RecorderOverlayView: View {
    @EnvironmentObject private var model: AppModel
    private let accent = Color(red: 0.84, green: 0.95, blue: 0.40)
    var body: some View {
        HStack(spacing: 12) {
            if model.isReviewing { ProgressView().controlSize(.small).frame(width: 28, height: 28) }
            else { WaveformBars().frame(width: 38, height: 30) }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.isReviewing ? "思考中…" : "正在口述").font(.system(size: 12, weight: .bold))
                Text(model.isReviewing ? "转写并整理文字，完成后自动粘贴" : "再按一下 Fn 结束")
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !model.isReviewing {
                Button { model.cancelRecording() } label: { Image(systemName: "xmark") }.buttonStyle(OverlayButtonStyle(tint: .gray.opacity(0.12)))
                Button { model.confirmRecording() } label: { Image(systemName: "checkmark") }.buttonStyle(OverlayButtonStyle(tint: accent))
            }
        }
        .padding(.horizontal, 15).frame(width: 360, height: 62)
        .background(.ultraThickMaterial).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.8), lineWidth: 1))
    }
}

private struct WaveformBars: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<7, id: \.self) { index in
                    let height = 7 + abs(sin(time * 5.5 + Double(index) * 0.75)) * 19
                    Capsule().fill(Color.primary.opacity(0.78)).frame(width: 3, height: height)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
