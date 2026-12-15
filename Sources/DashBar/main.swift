import AppKit
import CPrivateBridge
import Darwin

if CommandLine.arguments.contains("--diagnose") {
    print("Accessibility trusted:", AccessibilityBridge.isTrusted)
    print("Screen Recording allowed:", CGPreflightScreenCaptureAccess())
    let sysPids = AccessibilityBridge.systemMenuBarPIDs()
    print("System menu bar PIDs:", sysPids)
    for extra in AccessibilityBridge.menuBarExtras(for: sysPids) {
        print("  pid=\(extra.pid) idx=\(extra.index) x=\(Int(extra.x)) w=\(Int(extra.width)) id=\(extra.identifier) desc=\(extra.description)")
    }
    exit(0)
}

// Always restore the native macOS menu bar if DashBar is terminated by signal.
private func handleTerminationSignal(_ sig: Int32) {
    _ = db_set_menu_bar_visibility_override(0, false)
    _ = db_set_menu_bar_alpha(1.0)
    _exit(0)
}

signal(SIGINT, handleTerminationSignal)
signal(SIGTERM, handleTerminationSignal)
signal(SIGHUP, handleTerminationSignal)

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
