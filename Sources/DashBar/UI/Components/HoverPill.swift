import AppKit
import SwiftUI

extension NSPasteboard.PasteboardType {
    static let dashBarApp = NSPasteboard.PasteboardType("com.jadgardner.dashbar.app")
}

/// AppKit-backed interaction overlay that works reliably inside non-activating NSPanels:
/// - `.activeAlways` NSTrackingArea hover (never misses events when another app is frontmost)
/// - Left click (on mouseUp), right click (or Ctrl+click), middle click, and scroll wheel
/// - Drag-to-reorder taskbar app icons & drag-files-onto-app-icon (hover raises app, drop opens files)
/// - Delivers the exact AppKit screen rect of the element on every event.
struct BarInteractionOverlay: NSViewRepresentable {
    var onLeftClick: ((NSRect) -> Void)?
    var onRightClick: ((NSRect) -> Void)?
    var onMiddleClick: ((NSRect) -> Void)?
    var onHoverChanged: ((Bool, NSRect) -> Void)?
    var onScroll: ((CGFloat) -> Void)?

    // Optional drag-and-drop hooks (used by taskbar app icons)
    var dragAppBundleID: String? = nil
    var dragAppIcon: NSImage? = nil
    var onDropApp: ((String) -> Void)? = nil
    var onDragTargetChanged: ((Bool) -> Void)? = nil
    var onFileDragHover: (() -> Void)? = nil
    var onDropFiles: (([URL]) -> Void)? = nil

    func makeNSView(context: Context) -> InteractionView {
        let view = InteractionView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: InteractionView, context: Context) {
        update(nsView)
    }

    private func update(_ view: InteractionView) {
        view.onLeftClick = onLeftClick
        view.onRightClick = onRightClick
        view.onMiddleClick = onMiddleClick
        view.onHoverChanged = onHoverChanged
        view.onScroll = onScroll
        view.dragAppBundleID = dragAppBundleID
        view.dragAppIcon = dragAppIcon
        view.onDropApp = onDropApp
        view.onDragTargetChanged = onDragTargetChanged
        view.onFileDragHover = onFileDragHover
        view.onDropFiles = onDropFiles
        view.configureDragTypes()
    }

    final class InteractionView: NSView, NSDraggingSource {
        var onLeftClick: ((NSRect) -> Void)?
        var onRightClick: ((NSRect) -> Void)?
        var onMiddleClick: ((NSRect) -> Void)?
        var onHoverChanged: ((Bool, NSRect) -> Void)?
        var onScroll: ((CGFloat) -> Void)?

        var dragAppBundleID: String?
        var dragAppIcon: NSImage?
        var onDropApp: ((String) -> Void)?
        var onDragTargetChanged: ((Bool) -> Void)?
        var onFileDragHover: (() -> Void)?
        var onDropFiles: (([URL]) -> Void)?

        private var trackingArea: NSTrackingArea?
        private var mouseDownPoint: NSPoint?
        private var didStartDrag = false
        private var fileHoverTimer: Timer?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        func configureDragTypes() {
            var types: [NSPasteboard.PasteboardType] = []
            if onDropApp != nil { types.append(.dashBarApp) }
            if onDropFiles != nil || onFileDragHover != nil { types.append(.fileURL) }
            if types.isEmpty {
                unregisterDraggedTypes()
            } else {
                registerForDraggedTypes(types)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        private func currentScreenRect() -> NSRect {
            guard let window else { return .zero }
            return window.convertToScreen(convert(bounds, to: nil))
        }

        override func mouseEntered(with event: NSEvent) {
            onHoverChanged?(true, currentScreenRect())
        }

        override func mouseExited(with event: NSEvent) {
            onHoverChanged?(false, currentScreenRect())
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                onRightClick?(currentScreenRect())
                return
            }
            mouseDownPoint = convert(event.locationInWindow, from: nil)
            didStartDrag = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let bundleID = dragAppBundleID, !didStartDrag, let start = mouseDownPoint else {
                return
            }
            let current = convert(event.locationInWindow, from: nil)
            let dist = hypot(current.x - start.x, current.y - start.y)
            guard dist >= 7 else { return }

            didStartDrag = true
            let pbItem = NSPasteboardItem()
            pbItem.setString(bundleID, forType: .dashBarApp)
            let dragItem = NSDraggingItem(pasteboardWriter: pbItem)
            let iconImg = dragAppIcon ?? NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
            dragItem.setDraggingFrame(NSRect(x: bounds.midX - 11, y: bounds.midY - 11, width: 22, height: 22), contents: iconImg)
            beginDraggingSession(with: [dragItem], event: event, source: self)
        }

        override func mouseUp(with event: NSEvent) {
            defer {
                mouseDownPoint = nil
                didStartDrag = false
            }
            guard !didStartDrag, !event.modifierFlags.contains(.control) else { return }
            let local = convert(event.locationInWindow, from: nil)
            if bounds.insetBy(dx: -4, dy: -4).contains(local) {
                onLeftClick?(currentScreenRect())
            }
        }

        override func rightMouseDown(with event: NSEvent) {
            onRightClick?(currentScreenRect())
        }

        override func otherMouseUp(with event: NSEvent) {
            if event.buttonNumber == 2 {
                let local = convert(event.locationInWindow, from: nil)
                if bounds.insetBy(dx: -4, dy: -4).contains(local) {
                    onMiddleClick?(currentScreenRect())
                }
            } else {
                super.otherMouseUp(with: event)
            }
        }

        override func scrollWheel(with event: NSEvent) {
            if let onScroll {
                let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 100.0 : event.scrollingDeltaY / 15.0
                if abs(delta) > 0.001 {
                    onScroll(delta)
                }
            } else {
                super.scrollWheel(with: event)
            }
        }

        // MARK: - NSDraggingSource

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .withinApplication ? .move : []
        }

        // MARK: - NSDraggingDestination

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let pb = sender.draggingPasteboard
            if let sourceID = pb.string(forType: .dashBarApp),
               onDropApp != nil, sourceID != dragAppBundleID {
                onDragTargetChanged?(true)
                return .move
            }
            if pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
                onDragTargetChanged?(true)
                if let onFileDragHover {
                    fileHoverTimer?.invalidate()
                    fileHoverTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { _ in
                        Task { @MainActor in onFileDragHover() }
                    }
                }
                return .copy
            }
            return []
        }

        override func draggingExited(_ sender: NSDraggingInfo?) {
            fileHoverTimer?.invalidate()
            fileHoverTimer = nil
            onDragTargetChanged?(false)
        }

        override func draggingEnded(_ sender: NSDraggingInfo) {
            fileHoverTimer?.invalidate()
            fileHoverTimer = nil
            onDragTargetChanged?(false)
        }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            fileHoverTimer?.invalidate()
            fileHoverTimer = nil
            onDragTargetChanged?(false)

            let pb = sender.draggingPasteboard
            if let sourceID = pb.string(forType: .dashBarApp), let onDropApp {
                onDropApp(sourceID)
                return true
            }
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
               !urls.isEmpty, let onDropFiles {
                onDropFiles(urls)
                return true
            }
            return false
        }
    }
}

/// Reusable dark glass hover highlight row for popups and menus.
struct PopupRowButton: View {
    let title: String
    var systemImage: String? = nil
    var nsImage: NSImage? = nil
    var trailingText: String? = nil
    var trailingSystemImage: String? = nil
    var isEnabled: Bool = true
    var isDestructive: Bool = false
    var isHighlighted: Bool = false
    var indent: CGFloat = 0
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button {
            if isEnabled { action() }
        } label: {
            HStack(spacing: 8) {
                if indent > 0 {
                    Spacer().frame(width: indent)
                }
                if let nsImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 16, height: 16)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 18, alignment: .center)
                        .foregroundStyle(foregroundColor)
                }

                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 12)

                if let trailingText, !trailingText.isEmpty {
                    Text(trailingText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isEnabled ? Color.white.opacity(0.6) : Color.white.opacity(0.3))
                }
                if let trailingSystemImage {
                    Image(systemName: trailingSystemImage)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill((isHovered || isHighlighted) && isEnabled ? Color.white.opacity(0.18) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { isHovered = $0 }
    }

    private var foregroundColor: Color {
        if !isEnabled { return Color.white.opacity(0.35) }
        if isDestructive { return Color(red: 1.0, green: 0.42, blue: 0.42) }
        return Color.white.opacity(0.92)
    }
}

struct PopupSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(Color.white.opacity(0.48))
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PopupDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(height: 1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
    }
}
