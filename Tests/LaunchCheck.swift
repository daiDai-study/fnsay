import AppKit

// Opt-in: launch the actual release bundle, not the headless FakeSpeech harness.
// Leave it running and never terminate an instance the user already has open.
let path = URL(fileURLWithPath: "build/FnSay.app").standardizedFileURL
let identifier = "io.github.daidai-study.fnsay"
let existing = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
guard existing.allSatisfy({ $0.bundleURL?.standardizedFileURL == path }),
      NSRunningApplication.runningApplications(withBundleIdentifier: "org.opentypeless.app").isEmpty else {
    print("Close the previous app before testing FnSay to avoid competing for Fn.")
    exit(1)
}
let config = NSWorkspace.OpenConfiguration()
config.activates = false
let app: NSRunningApplication = await withCheckedContinuation { continuation in
    NSWorkspace.shared.openApplication(at: path, configuration: config) { app, error in
        guard let app else {
            print(error?.localizedDescription ?? "Launch failed")
            exit(1)
        }
        continuation.resume(returning: app)
    }
}
let pid = app.processIdentifier
let wasRunning = existing.contains { $0.processIdentifier == pid }

for _ in 0..<40 {
    try await Task.sleep(nanoseconds: 250_000_000)
    if app.isTerminated { break }
    guard app.isFinishedLaunching, app.bundleURL?.standardizedFileURL == path else { continue }
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    let windows = info as? [[String: Any]] ?? []
    let mainVisible = windows.contains { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
              let bounds = window[kCGWindowBounds as String] as? [String: NSNumber] else { return false }
        return (bounds["Width"]?.intValue ?? 0) >= 720 && (bounds["Height"]?.intValue ?? 0) >= 520
    }
    if mainVisible {
        print(wasRunning ? "Verified existing main window (not a cold launch)" : "Passed: cold launch and main window")
        exit(0)
    }
}
print("Failed: application exited or no main window appeared within 10 seconds")
exit(1)
