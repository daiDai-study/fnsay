import SwiftUI

@main
struct FnSayApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    init() {
        SettingsKeys.importLegacySettings(into: .standard)
    }

    var body: some Scene {
        Window("FnSay", id: "dictation") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.models)
                .frame(minWidth: 720, minHeight: 520)
        }
        .defaultSize(width: 820, height: 620)
        .windowStyle(.hiddenTitleBar)

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(model.models)
        }

        MenuBarExtra {
            Button(model.actionTitle) {
                model.toggleRecording()
            }
            .disabled(model.isReviewing || model.stage == .requesting)
            if model.stage == .shaping { Button("使用原始转写") { model.useTranscript() } }
            if model.isBusy { Button("取消本次口述") { model.cancelRecording() } }
            if !model.output.isEmpty { Button("复制上次结果") { model.copyOutput() } }

            Button("打开 FnSay") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "dictation")
            }

            Button("设置…") {
                SettingsWindowController.show(model: model)
            }

            Divider()
            Button("退出") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: model.isRecording ? "waveform.circle.fill" : "waveform.circle")
        }
    }
}
