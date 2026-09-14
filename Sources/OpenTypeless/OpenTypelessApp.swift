import SwiftUI

@main
struct OpenTypelessApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Open Typeless") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 520)
        }
        .defaultSize(width: 820, height: 620)
        .windowStyle(.hiddenTitleBar)

        Settings {
            SettingsView()
                .environmentObject(model)
        }

        MenuBarExtra {
            Button(model.isReviewing ? "思考中…" : model.isRecording ? "完成口述" : "开始口述") {
                model.toggleRecording()
            }
            .disabled(model.isReviewing)

            Button("打开 Open Typeless") {
                NSApplication.shared.activate(ignoringOtherApps: true)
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
