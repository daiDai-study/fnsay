import AppKit
import ApplicationServices

enum TextInjector {
    private static var didRequestAccessibility = false

    static func requestAccessibilityIfNeeded() {
        guard !AXIsProcessTrusted(), !didRequestAccessibility else { return }
        didRequestAccessibility = true
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }
    struct Target {
        let application: NSRunningApplication?
        fileprivate let focusedElement: AXUIElement?
        fileprivate let selectedRange: CFTypeRef?
    }

    static func captureTarget(application: NSRunningApplication?) -> Target {
        guard AXIsProcessTrusted() else {
            return Target(application: application, focusedElement: nil, selectedRange: nil)
        }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue) == .success,
              let focusedValue else {
            return Target(application: application, focusedElement: nil, selectedRange: nil)
        }
        let element = unsafeBitCast(focusedValue, to: AXUIElement.self)
        var selectedRange: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selectedRange)
        return Target(application: application, focusedElement: element, selectedRange: selectedRange)
    }

    static func restore(_ target: Target) {
        if target.application?.isActive != true {
            target.application?.activate(options: [.activateIgnoringOtherApps])
        }
        guard let element = target.focusedElement else { return }
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        if let selectedRange = target.selectedRange {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, selectedRange)
        }
    }

    static func paste(_ text: String) -> Bool {
        if !AXIsProcessTrusted() {
            // macOS can show this prompt repeatedly when called in a retry loop.
            // Ask once per process, then let the caller report the missing permission.
            requestAccessibilityIfNeeded()
            return false
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false) else { return false }
        keyDown.flags = .maskCommand; keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap); keyUp.post(tap: .cghidEventTap)
        return true
    }
}
