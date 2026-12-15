import AppKit
import SwiftUI

/// Borderless, non-activating floating panel used for dropdown popups.
final class FloatingPopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }
}

/// Coordinates all interactive dropdown popups across every display:
/// only one popup is open at a time, always anchored on the clicked screen,
/// automatically dismissed on any outside click, Escape key, or app switch.
@MainActor
final class PopupManager: ObservableObject {
    @Published private(set) var activePopupID: String?

    private let panel = FloatingPopupPanel()
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var onDismiss: (() -> Void)?
    private var opensUpward: Bool = false

    enum Alignment {
        case leading
        case center
        case trailing
    }

    func isOpen(_ id: String) -> Bool {
        activePopupID == id && panel.isVisible
    }

    func toggle<Content: View>(
        id: String,
        anchorScreenRect: NSRect,
        screen: NSScreen,
        alignment: Alignment = .center,
        wantsKeyboardFocus: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        if isOpen(id) {
            close()
            return
        }
        show(
            id: id,
            anchorScreenRect: anchorScreenRect,
            screen: screen,
            alignment: alignment,
            wantsKeyboardFocus: wantsKeyboardFocus,
            onDismiss: onDismiss,
            content: content
        )
    }

    func show<Content: View>(
        id: String,
        anchorScreenRect: NSRect,
        screen: NSScreen,
        alignment: Alignment = .center,
        wantsKeyboardFocus: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        removeMonitors()
        self.onDismiss = onDismiss
        self.activePopupID = id
        self.opensUpward = anchorScreenRect.midY < screen.frame.midY

        let hosting = NSHostingController(rootView: PopupChrome { content() })
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize

        let clampedW = min(max(size.width, 160), screen.frame.width - 16)
        let clampedH = min(max(size.height, 32), screen.frame.height - 60)

        var originX: CGFloat
        switch alignment {
        case .leading:
            originX = anchorScreenRect.minX
        case .center:
            originX = anchorScreenRect.midX - clampedW / 2
        case .trailing:
            originX = anchorScreenRect.maxX - clampedW
        }

        let minX = screen.frame.minX + 6
        let maxX = screen.frame.maxX - clampedW - 6
        originX = min(max(originX, minX), max(minX, maxX))

        let originY: CGFloat
        if opensUpward {
            originY = min(screen.frame.maxY - clampedH - 8, anchorScreenRect.maxY + 4)
        } else {
            originY = max(screen.frame.minY + 8, anchorScreenRect.minY - clampedH - 4)
        }
        let frame = NSRect(x: originX, y: originY, width: clampedW, height: clampedH)

        panel.contentViewController = hosting
        panel.setFrame(frame, display: true)
        if wantsKeyboardFocus {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
        installMonitors(anchorRect: anchorScreenRect)
    }

    /// Resizes the currently visible popup (e.g. when a submenu expands or search results change)
    /// while keeping its anchored edge pinned cleanly.
    func updateSize() {
        guard panel.isVisible, let view = panel.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        let current = panel.frame
        let screen = panel.screen ?? NSScreen.main
        let maxH = (screen?.frame.height ?? 900) - 60
        let newW = min(max(size.width, 160), (screen?.frame.width ?? 1440) - 16)
        let newH = min(max(size.height, 32), maxH)
        let newY: CGFloat
        if opensUpward {
            newY = current.minY
        } else {
            newY = max((screen?.frame.minY ?? 0) + 8, current.maxY - newH)
        }
        var newX = current.minX
        if let screen {
            newX = min(max(newX, screen.frame.minX + 6), screen.frame.maxX - newW - 6)
        }
        panel.setFrame(NSRect(x: newX, y: newY, width: newW, height: newH), display: true)
    }

    func close() {
        removeMonitors()
        let cb = onDismiss
        onDismiss = nil
        activePopupID = nil
        if panel.isVisible {
            panel.orderOut(nil)
            panel.contentViewController = nil
        }
        cb?()
    }

    private func installMonitors(anchorRect: NSRect) {
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.close()
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            let loc = NSEvent.mouseLocation
            if self.panel.frame.contains(loc) || anchorRect.insetBy(dx: -4, dy: -4).contains(loc) {
                return event
            }
            self.close()
            return event
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.close()
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localClickMonitor { NSEvent.removeMonitor(m); localClickMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }
}

/// Shared frosted dark glass container for all DashBar popups.
struct PopupChrome<Content: View>: View {
    var padding: CGFloat = 5
    let content: Content

    init(padding: CGFloat = 5, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .fixedSize()
            .background {
                ZStack {
                    VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                    Color(nsColor: NSColor(red: 0.11, green: 0.11, blue: 0.15, alpha: 0.62))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            )
            .environment(\.colorScheme, .dark)
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}
