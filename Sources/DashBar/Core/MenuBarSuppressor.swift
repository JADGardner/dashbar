import AppKit
import CPrivateBridge
import Foundation

/// Keeps macOS's native menu bar transparent while DashBar is active in top-bar replacement mode,
/// re-applies immediately on wake / unlock / display changes, and always restores full opacity on exit.
@MainActor
final class MenuBarSuppressor {
    private var timer: Timer?
    private(set) var isSuppressed = false
    private var revealTimer: Timer?

    init() {
        let ws = NSWorkspace.shared.notificationCenter
        let wsNames: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in wsNames {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.reapplySoon() }
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reapplySoon() }
        }
    }

    func setSuppressed(_ enabled: Bool) {
        revealTimer?.invalidate()
        revealTimer = nil

        if enabled {
            isSuppressed = true
            _ = db_set_menu_bar_alpha(0.0)
            startKeepAliveTimer()
        } else {
            isSuppressed = false
            timer?.invalidate()
            timer = nil
            _ = db_set_menu_bar_alpha(1.0)
        }
    }

    /// Temporarily reveals the native macOS menu bar for `seconds` (escape hatch / debugging).
    func revealTemporarily(seconds: TimeInterval = 8) {
        timer?.invalidate()
        timer = nil
        _ = db_set_menu_bar_alpha(1.0)
        _ = db_set_menu_bar_visibility_override(0, true)

        revealTimer?.invalidate()
        revealTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                _ = db_set_menu_bar_visibility_override(0, false)
                if self.isSuppressed {
                    _ = db_set_menu_bar_alpha(0.0)
                    self.startKeepAliveTimer()
                }
            }
        }
    }

    func restoreImmediately() {
        timer?.invalidate()
        timer = nil
        revealTimer?.invalidate()
        revealTimer = nil
        isSuppressed = false
        _ = db_set_menu_bar_visibility_override(0, false)
        _ = db_set_menu_bar_alpha(1.0)
    }

    private func reapplySoon() {
        guard isSuppressed, revealTimer == nil else { return }
        _ = db_set_menu_bar_alpha(0.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.isSuppressed, self.revealTimer == nil else { return }
            _ = db_set_menu_bar_alpha(0.0)
        }
    }

    private func startKeepAliveTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isSuppressed, self.revealTimer == nil else { return }
                _ = db_set_menu_bar_alpha(0.0)
            }
        }
    }
}
