import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit
import SwiftUI

struct WindowThumbnail: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let title: String
    let image: NSImage?
    let aspectRatio: CGFloat
}

enum PreviewContent {
    case windows([WindowThumbnail])
    case needsPermission
}

/// Captures live window thumbnails directly into memory using ScreenCaptureKit,
/// with a single, race-free hover state machine owning one floating preview NSPanel.
@MainActor
final class WindowPreviewService: ObservableObject {
    @Published private(set) var activeBundleID: String?
    @Published private(set) var activeAppName: String = ""
    @Published private(set) var content: PreviewContent = .windows([])
    @Published private(set) var isVisible: Bool = false

    private let panel = FloatingPreviewPanel()
    private let configStore: ConfigStore
    private var hoverGeneration: UInt64 = 0
    private var pendingTask: Task<Void, Never>?
    private var mouseWatchTimer: Timer?
    private var mouseOutsideSince: Date?

    private var activeIconRect: NSRect = .zero
    private var activeScreen: NSScreen?

    // Short-lived in-memory thumbnail cache so re-hovering feels instantaneous
    private var imageCache: [CGWindowID: (image: NSImage, capturedAt: Date)] = [:]
    private let cacheTTL: TimeInterval = 3.0

    init(configStore: ConfigStore) {
        self.configStore = configStore
        let hosting = NSHostingController(rootView: WindowPreviewView(service: self))
        panel.contentViewController = hosting
    }

    func iconEntered(app: TaskbarApp, iconScreenRect: NSRect, screen: NSScreen) {
        guard configStore.config.showWindowPreviews, let pid = app.pid else {
            return
        }

        mouseOutsideSince = nil

        if isVisible && activeBundleID == app.bundleID {
            activeIconRect = iconScreenRect
            activeScreen = screen
            return
        }

        hoverGeneration &+= 1
        let gen = hoverGeneration
        pendingTask?.cancel()

        let delay = isVisible ? 0.08 : configStore.config.previewDelaySeconds
        let appName = app.name
        let bundleID = app.bundleID

        pendingTask = Task { [weak self] in
            guard let self else { return }

            // Start capturing immediately while the hover delay runs out
            async let captured = self.captureWindows(for: pid)

            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if Task.isCancelled || self.hoverGeneration != gen { return }

            let result = await captured
            if Task.isCancelled || self.hoverGeneration != gen { return }

            // Verify cursor is still over the hovered icon (or our preview panel)
            let mouse = NSEvent.mouseLocation
            let hitIcon = iconScreenRect.insetBy(dx: -6, dy: -6).contains(mouse)
            let hitPanel = self.isVisible && self.panel.frame.contains(mouse)
            guard hitIcon || hitPanel else { return }

            self.present(
                bundleID: bundleID,
                appName: appName,
                result: result,
                iconScreenRect: iconScreenRect,
                screen: screen
            )
        }
    }

    func iconExited(bundleID: String) {
        // If we haven't opened a preview for this app yet, cancel its pending hover immediately
        if activeBundleID != bundleID || !isVisible {
            hoverGeneration &+= 1
            pendingTask?.cancel()
            pendingTask = nil
        }
        // If visible, the mouseWatchTimer handles dismissal once cursor leaves icon+bridge+panel
    }

    func focus(window: WindowThumbnail) {
        hide()
        AccessibilityBridge.focusWindow(pid: window.pid, windowID: window.id)
    }

    func closeWindow(_ window: WindowThumbnail) {
        _ = AccessibilityBridge.closeWindow(pid: window.pid, windowID: window.id)
        if case .windows(var list) = content {
            list.removeAll { $0.id == window.id }
            if list.isEmpty {
                hide()
            } else {
                content = .windows(list)
                repositionPanel()
            }
        }
    }

    func requestScreenRecordingPermission() {
        hide()
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func hide() {
        hoverGeneration &+= 1
        pendingTask?.cancel()
        pendingTask = nil
        mouseWatchTimer?.invalidate()
        mouseWatchTimer = nil
        mouseOutsideSince = nil
        activeBundleID = nil
        isVisible = false
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    // MARK: - Presentation & mouse tracking

    private func present(
        bundleID: String,
        appName: String,
        result: PreviewContent,
        iconScreenRect: NSRect,
        screen: NSScreen
    ) {
        if case .windows(let list) = result, list.isEmpty {
            hide()
            return
        }

        activeBundleID = bundleID
        activeAppName = appName
        content = result
        activeIconRect = iconScreenRect
        activeScreen = screen
        isVisible = true

        repositionPanel()
        panel.orderFrontRegardless()
        startMouseWatch()
    }

    private func repositionPanel() {
        guard let screen = activeScreen else { return }
        let hosting = NSHostingController(rootView: WindowPreviewView(service: self))
        hosting.view.layoutSubtreeIfNeeded()
        let fitting = hosting.view.fittingSize
        let width = min(max(fitting.width, 130), screen.frame.width - 16)
        let height = min(max(fitting.height, 36), 220)

        let idealX = activeIconRect.midX - width / 2
        let minX = screen.frame.minX + 6
        let maxX = screen.frame.maxX - width - 6
        let originX = min(max(idealX, minX), max(minX, maxX))

        let opensUpward = activeIconRect.midY < screen.frame.midY
        let originY: CGFloat
        if opensUpward {
            originY = min(screen.frame.maxY - height - 8, activeIconRect.maxY + 4)
        } else {
            originY = max(screen.frame.minY + 8, activeIconRect.minY - height - 4)
        }

        panel.contentViewController = hosting
        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
    }

    private func startMouseWatch() {
        mouseWatchTimer?.invalidate()
        mouseOutsideSince = nil
        mouseWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkMousePosition() }
        }
    }

    private func checkMousePosition() {
        guard isVisible else {
            mouseWatchTimer?.invalidate()
            mouseWatchTimer = nil
            return
        }

        let mouse = NSEvent.mouseLocation
        let panelFrame = panel.frame.insetBy(dx: -8, dy: -8)
        let iconFrame = activeIconRect.insetBy(dx: -8, dy: -8)
        // Bridge between the icon and preview panel (works for both top and bottom bar placement)
        let bridgeMinY = min(iconFrame.maxY, panelFrame.maxY) - 2
        let bridgeMaxY = max(iconFrame.minY, panelFrame.minY) + 2
        let bridgeFrame = NSRect(
            x: min(iconFrame.minX, panelFrame.minX),
            y: min(bridgeMinY, bridgeMaxY),
            width: max(iconFrame.maxX, panelFrame.maxX) - min(iconFrame.minX, panelFrame.minX),
            height: abs(bridgeMaxY - bridgeMinY) + 4
        )

        if panelFrame.contains(mouse) || iconFrame.contains(mouse) || bridgeFrame.contains(mouse) {
            mouseOutsideSince = nil
            return
        }

        let now = Date()
        if let since = mouseOutsideSince {
            if now.timeIntervalSince(since) >= 0.16 {
                hide()
            }
        } else {
            mouseOutsideSince = now
        }
    }

    // MARK: - ScreenCaptureKit capture

    private func captureWindows(for pid: pid_t) async -> PreviewContent {
        guard CGPreflightScreenCaptureAccess() else {
            return .needsPermission
        }

        let existingCache = imageCache
        let ttl = cacheTTL

        let captured: ([WindowThumbnail], [CGWindowID: NSImage]) = await Task.detached(priority: .userInitiated) {
            guard let shareable = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else {
                return ([], [:])
            }

            let matching = shareable.windows
                .filter { w in
                    w.owningApplication?.processID == pid &&
                    w.windowLayer == 0 &&
                    !(w.title ?? "").isEmpty &&
                    w.frame.width >= 100 &&
                    w.frame.height >= 60
                }
                .sorted { $0.windowID < $1.windowID }
                .prefix(8)

            guard !matching.isEmpty else { return ([], [:]) }

            let maxW: CGFloat = 220
            let maxH: CGFloat = 132
            let now = Date()
            var newCacheEntries: [CGWindowID: NSImage] = [:]

            let results: [WindowThumbnail] = await withTaskGroup(of: (Int, WindowThumbnail, NSImage?).self) { group in
                for (idx, window) in matching.enumerated() {
                    let wid = window.windowID
                    let title = window.title ?? ""
                    let wSize = window.frame.size
                    let ratio = max(0.6, min(2.4, wSize.width / max(1, wSize.height)))

                    if let cached = existingCache[wid], now.timeIntervalSince(cached.capturedAt) < ttl {
                        group.addTask {
                            (idx, WindowThumbnail(id: wid, pid: pid, title: title, image: cached.image, aspectRatio: ratio), nil)
                        }
                        continue
                    }

                    group.addTask {
                        let scale = min(maxW / max(1, wSize.width), maxH / max(1, wSize.height))
                        let targetW = max(1, Int((wSize.width * scale * 2).rounded()))
                        let targetH = max(1, Int((wSize.height * scale * 2).rounded()))

                        let filter = SCContentFilter(desktopIndependentWindow: window)
                        let cfg = SCStreamConfiguration()
                        cfg.width = targetW
                        cfg.height = targetH
                        cfg.showsCursor = false
                        cfg.ignoreShadowsSingleWindow = true

                        let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                        let nsImage = cgImage.map { NSImage(cgImage: $0, size: NSSize(width: targetW / 2, height: targetH / 2)) }
                        return (idx, WindowThumbnail(id: wid, pid: pid, title: title, image: nsImage, aspectRatio: ratio), nsImage)
                    }
                }

                var ordered: [(Int, WindowThumbnail)] = []
                for await (idx, thumb, freshImage) in group {
                    ordered.append((idx, thumb))
                    if let freshImage {
                        newCacheEntries[thumb.id] = freshImage
                    }
                }
                return ordered.sorted { $0.0 < $1.0 }.map(\.1)
            }

            return (results, newCacheEntries)
        }.value

        let now = Date()
        for (wid, img) in captured.1 {
            imageCache[wid] = (img, now)
        }
        // Prune expired cache entries
        imageCache = imageCache.filter { now.timeIntervalSince($0.value.capturedAt) < 15 }

        return .windows(captured.0)
    }
}

final class FloatingPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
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
