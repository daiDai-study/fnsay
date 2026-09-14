import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static var shared: SettingsWindowController?
    private let window: NSWindow

    private init(model: AppModel) {
        let content = SettingsView().environmentObject(model)
        let hosting = NSHostingController(rootView: content)
        window = NSWindow(contentViewController: hosting)
        window.title = "Open Typeless 设置"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.setContentSize(NSSize(width: 680, height: 760))
        window.minSize = NSSize(width: 620, height: 660)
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
