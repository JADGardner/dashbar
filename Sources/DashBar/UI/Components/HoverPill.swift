import AppKit
import SwiftUI

/// AppKit-backed interaction overlay that works reliably inside non-activating NSPanels:
/// - `.activeAlways` NSTrackingArea hover (never misses events when another app is frontmost)
/// - Left click, right click (or Ctrl+click), and scroll wheel
/// - Delivers the exact AppKit screen rect of the element on every event.
struct BarInteractionOverlay: NSViewRepresentable {
    var onLeftClick: ((NSRect) -> Void)?
    var onRightClick: ((NSRect) -> Void)?
    var onHoverChanged: ((Bool, NSRect) -> Void)?
    var onScroll: ((CGFloat) -> Void)?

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
        view.onHoverChanged = onHoverChanged
        view.onScroll = onScroll
    }

    final class InteractionView: NSView {
        var onLeftClick: ((NSRect) -> Void)?
        var onRightClick: ((NSRect) -> Void)?
        var onHoverChanged: ((Bool, NSRect) -> Void)?
        var onScroll: ((CGFloat) -> Void)?

        private var trackingArea: NSTrackingArea?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard !event.modifierFlags.contains(.control) else { return }
            let local = convert(event.locationInWindow, from: nil)
            if bounds.insetBy(dx: -4, dy: -4).contains(local) {
                onLeftClick?(currentScreenRect())
            }
        }

        override func rightMouseDown(with event: NSEvent) {
            onRightClick?(currentScreenRect())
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
                    .fill(isHovered && isEnabled ? Color.white.opacity(0.18) : Color.clear)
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
