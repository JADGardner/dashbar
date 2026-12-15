import AppKit
import SwiftUI

/// Non-activating borderless bar panel pinned above the native macOS menu bar.
final class BarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(frame: NSRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        // Sit just above the native menu bar (.statusBar = 25) so we cover it cleanly,
        // while staying below popups (.popUpMenu = 101) and alerts.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary
        ]
    }
}

@MainActor
final class BarWindowController {
    private(set) var metrics: DisplayMetrics
    private(set) var screen: NSScreen
    let panel: BarPanel
    private var hostingController: NSHostingController<AnyView>

    init(metrics: DisplayMetrics, screen: NSScreen, content: AnyView) {
        self.metrics = metrics
        self.screen = screen
        self.panel = BarPanel(frame: metrics.barFrame)
        self.hostingController = NSHostingController(rootView: content)
        self.hostingController.view.frame = NSRect(origin: .zero, size: metrics.barFrame.size)
        self.hostingController.view.autoresizingMask = [.width, .height]
        self.panel.contentViewController = hostingController
    }

    func show() {
        panel.setFrame(metrics.barFrame, display: true)
        panel.orderFrontRegardless()
    }

    func update(metrics: DisplayMetrics, screen: NSScreen, content: AnyView) {
        self.metrics = metrics
        self.screen = screen
        self.hostingController.rootView = content
        self.panel.setFrame(metrics.barFrame, display: true)
        self.panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
    }
}
