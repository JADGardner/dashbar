import AppKit
import SwiftUI

/// Non-activating borderless bar panel pinned above the native macOS menu bar.
final class BarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Prevent AppKit from clamping the bar below the native menu bar or shifting it
    /// during multi-monitor display reconfigurations.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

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
            .ignoresCycle
        ]
    }
}

@MainActor
final class BarWindowController {
    private(set) var metrics: DisplayMetrics
    private(set) var screen: NSScreen
    private(set) var isHiddenForFullscreen: Bool = false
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

    /// When `allowOverFullscreen` is false (default when auto-hide in fullscreen is enabled),
    /// omitting `.fullScreenAuxiliary` lets macOS natively and instantaneously hide the bar
    /// on native Fullscreen Spaces (YouTube, Safari, Chrome, games, etc.) with zero flicker.
    func setAllowOverFullscreen(_ allow: Bool) {
        var behavior: NSWindow.CollectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle
        ]
        if allow {
            behavior.insert(.fullScreenAuxiliary)
        }
        if panel.collectionBehavior != behavior {
            panel.collectionBehavior = behavior
        }
    }

    func show() {
        panel.setFrame(metrics.barFrame, display: true)
        if !isHiddenForFullscreen {
            panel.orderFrontRegardless()
        }
    }

    func update(metrics: DisplayMetrics, screen: NSScreen, content: AnyView) {
        self.metrics = metrics
        self.screen = screen
        self.hostingController.rootView = content
        self.panel.setFrame(metrics.barFrame, display: true)
        if !isHiddenForFullscreen {
            self.panel.orderFrontRegardless()
        }
    }

    func setHiddenForFullscreen(_ hidden: Bool) {
        guard hidden != isHiddenForFullscreen else { return }
        isHiddenForFullscreen = hidden
        if hidden {
            panel.orderOut(nil)
        } else {
            panel.setFrame(metrics.barFrame, display: true)
            panel.orderFrontRegardless()
        }
    }

    func snapToBarFrameIfNeeded() {
        let target = metrics.barFrame
        if panel.frame != target {
            panel.setFrame(target, display: true)
            if !isHiddenForFullscreen {
                panel.orderFrontRegardless()
            }
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
    }
}
