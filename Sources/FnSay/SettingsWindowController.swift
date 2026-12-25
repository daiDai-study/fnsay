import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static var shared: SettingsWindowController?
    private let window: NSWindow

    private init(model: AppModel) {
        let content = SettingsView().environmentObject(model).environmentObject(model.models)
        let hosting = NSHostingController(rootView: content)
        window = NSWindow(contentViewController: hosting)
        window.title = "FnSay 设置"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.appearance = NSAppearance(named: .aqua)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .white
        window.setContentSize(NSSize(width: 680, height: 620))
        window.contentMinSize = NSSize(width: 620, height: 550)
        window.center()
        super.init()
        window.delegate = self
    }

    static func show(model: AppModel) {
        NSApp.activate(ignoringOtherApps: true)
        if let shared {
            shared.window.orderFrontRegardless()
            shared.window.makeKey()
        } else {
            let controller = SettingsWindowController(model: model)
            shared = controller
            controller.window.orderFrontRegardless()
            controller.window.makeKey()
        }
    }
}
