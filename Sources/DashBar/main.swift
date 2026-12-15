import AppKit
import CPrivateBridge
import Darwin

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
