import AppKit
import CoreGraphics
import Foundation
import SwiftUI

struct DisplayMetrics: Equatable {
    let displayID: CGDirectDisplayID
    let uuid: String
    let localizedName: String
    let frame: NSRect
    let barPosition: BarPosition
    let barHeight: CGFloat
    let scale: CGFloat
    /// Relative to screen's minX (0 ... frame.width). Equal when there is no notch.
    let notchLeft: CGFloat
    let notchRight: CGFloat

    var hasNotch: Bool { notchRight > notchLeft }
    var notchWidth: CGFloat { max(0, notchRight - notchLeft) }
    var barFrame: NSRect {
        let y = barPosition == .top ? (frame.maxY - barHeight) : frame.minY
        return NSRect(
            x: frame.minX,
            y: y,
            width: frame.width,
            height: barHeight
        )
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    var displayUUID: String {
        guard let cfUUID = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return "display-\(displayID)"
        }
        return CFUUIDCreateString(nil, cfUUID) as String
    }

    func dashBarMetrics(position: BarPosition, baseHeight: Double, scale: Double) -> DisplayMetrics {
        let scaledHeight = CGFloat(baseHeight * scale).rounded()
        let safeTop = safeAreaInsets.top
        let notchLeft: CGFloat
        let notchRight: CGFloat

        if position == .top, safeTop > 0, let auxLeft = auxiliaryTopLeftArea, let auxRight = auxiliaryTopRightArea {
            let margin: CGFloat = 4
            notchLeft = max(0, auxLeft.width - margin)
            notchRight = min(frame.width, (auxRight.minX - frame.minX) + margin)
        } else {
            notchLeft = frame.width / 2
            notchRight = frame.width / 2
        }

        return DisplayMetrics(
            displayID: displayID,
            uuid: displayUUID,
            localizedName: localizedName,
            frame: frame,
            barPosition: position,
            barHeight: scaledHeight,
            scale: CGFloat(scale),
            notchLeft: notchLeft,
            notchRight: notchRight
        )
    }
}

/// Manages one independent `BarWindowController` per connected `NSScreen`.
/// Diffs screen metrics on wake / display change so unlocking the screen NEVER flickers or rebuilds unchanged bars.
@MainActor
final class ScreenManager: ObservableObject {
    @Published private(set) var displays: [DisplayMetrics] = []

    private var controllers: [CGDirectDisplayID: BarWindowController] = [:]
    private let configStore: ConfigStore
    private let makeBarView: (DisplayMetrics, NSScreen) -> AnyView

    init(configStore: ConfigStore, makeBarView: @escaping (DisplayMetrics, NSScreen) -> AnyView) {
        self.configStore = configStore
        self.makeBarView = makeBarView

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncScreens()
                // WindowServer sometimes finishes repositioning existing windows slightly
                // after the screen-parameters notification fires; re-verify frames shortly after.
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.syncScreens()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncScreens()
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.syncScreens()
            }
        }
    }

    func syncScreens(forceReload: Bool = false) {
        let screens = NSScreen.screens
        var newDisplays: [DisplayMetrics] = []
        var activeIDs: Set<CGDirectDisplayID> = []

        for screen in screens {
            let uuid = screen.displayUUID
            let scale = configStore.scale(forDisplayUUID: uuid)
            let metrics = screen.dashBarMetrics(
                position: configStore.config.barPosition,
                baseHeight: configStore.config.barHeight,
                scale: scale
            )
            newDisplays.append(metrics)
            activeIDs.insert(metrics.displayID)

            if let existing = controllers[metrics.displayID] {
                if forceReload || existing.metrics != metrics {
                    existing.update(metrics: metrics, screen: screen, content: makeBarView(metrics, screen))
                } else {
                    existing.snapToBarFrameIfNeeded()
                }
            } else {
                let controller = BarWindowController(
                    metrics: metrics,
                    screen: screen,
                    content: makeBarView(metrics, screen)
                )
                controllers[metrics.displayID] = controller
                controller.show()
            }
        }

        // Remove bars for disconnected displays
        for (did, controller) in controllers where !activeIDs.contains(did) {
            controller.close()
            controllers.removeValue(forKey: did)
        }

        if displays != newDisplays {
            displays = newDisplays
        }
    }
}
