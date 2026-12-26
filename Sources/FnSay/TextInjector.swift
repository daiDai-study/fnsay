import AppKit
import ApplicationServices

struct TextInjector {
    enum Failure: Error {
        case accessibility, targetUnavailable, paste

        var reason: String {
            switch self {
            case .accessibility: return "未开启辅助功能"
            case .targetUnavailable: return "原应用未在前台或已退出"
            case .paste: return "无法发送粘贴指令"
            }
        }
    }

    struct Target {
        let application: NSRunningApplication
        let name: String
        fileprivate var focusedElement: AXUIElement?
        fileprivate var selectedRange: CFTypeRef?

        init(application: NSRunningApplication, name: String? = nil) {
            self.application = application
            self.name = name ?? application.localizedName ?? "原应用"
        }
    }

    /// True if the target needed activation and paste must wait for it.
    let restore: (Target) -> Bool
    let paste: (String, Target) -> Result<Void, Failure>
    let copy: (String) -> Bool
    static let system = TextInjector(restore: restoreFocus, paste: sendPaste, copy: copyText)

    static func captureTarget(application: NSRunningApplication) -> Target {
        var target = Target(application: application)
        guard AXIsProcessTrusted() else { return target }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue) == .success,
              let focusedValue else {
            return target
        }
        let element = unsafeBitCast(focusedValue, to: AXUIElement.self)
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == application.processIdentifier else { return target }
        target.focusedElement = element
        AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &target.selectedRange)
        return target
    }

    private static func restoreFocus(_ target: Target) -> Bool {
        let needsActivation = !target.application.isActive
        if needsActivation {
            target.application.activate(options: [.activateIgnoringOtherApps])
        }
        guard let element = target.focusedElement else { return needsActivation }
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        if let selectedRange = target.selectedRange {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, selectedRange)
        }
        return needsActivation
    }

    private static func copyText(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }

    private static func sendPaste(_ text: String, to target: Target) -> Result<Void, Failure> {
        // Focus and trust can both change while the destination activates.
        guard AXIsProcessTrusted() else { return .failure(.accessibility) }
        guard target.application.isActive else { return .failure(.targetUnavailable) }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false),
              copyText(text) else { return .failure(.paste) }
        guard target.application.isActive else { return .failure(.targetUnavailable) }
        keyDown.flags = .maskCommand; keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap); keyUp.post(tap: .cghidEventTap)
        return .success(())
    }
}
