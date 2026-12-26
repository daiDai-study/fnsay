import AppKit

final class GlobalHotKey {
    var onPress: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var fnIsDown = false
    var suppressesSystemFnAction: Bool { eventTap != nil }

    deinit {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }

    // Called on launch and on permission changes. Never stack multiple monitors.
    func updateRegistration(accessibility: Bool) {
        if accessibility {
            if eventTap != nil { return }
            if registerSuppressingTap(at: .cgSessionEventTap) {
                removeFallbackMonitors()
                return
            }
        } else if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
            self.eventTap = nil
            runLoopSource = nil
            fnIsDown = false
        }
        if globalMonitor == nil && localMonitor == nil { registerFallbackMonitors() }
    }

    private func registerSuppressingTap(at location: CGEventTapLocation) -> Bool {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { proxy, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let eventTap = hotKey.eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard type == .flagsChanged else { return Unmanaged.passUnretained(event) }

            // macOS may map standalone Fn to Character Viewer. Consume both
            // edges of Fn while allowing all unrelated modifier events through.
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard keyCode == 63 else { return Unmanaged.passUnretained(event) }

            let nowDown = event.flags.contains(.maskSecondaryFn)
            if nowDown != hotKey.fnIsDown {
                hotKey.fnIsDown = nowDown
                if nowDown {
                    DispatchQueue.main.async { [weak hotKey] in hotKey?.onPress?() }
                }
            }
            return nil
        }

        guard let tap = CGEvent.tapCreate(
            tap: location,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        eventTap = tap
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
            return false
        }
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func registerFallbackMonitors() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFallback(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFallback(event)
            return event
        }
    }

    private func removeFallbackMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        fnIsDown = false
    }

    private func handleFallback(_ event: NSEvent) {
        guard event.keyCode == 63 else { return }
        let nowDown = event.modifierFlags.contains(.function)
        guard nowDown != fnIsDown else { return }
        fnIsDown = nowDown
        if nowDown { onPress?() }
    }
}
