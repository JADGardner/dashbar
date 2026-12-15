import AppKit
import Combine
import CoreGraphics
import Foundation

struct TaskbarApp: Identifiable, Equatable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
    let pid: pid_t?
    let isPinned: Bool
    let isRunning: Bool
    let isFrontmost: Bool
    let isHidden: Bool
    let windowCount: Int
    let badge: String?
    let icon: NSImage

    static func == (lhs: TaskbarApp, rhs: TaskbarApp) -> Bool {
        lhs.bundleID == rhs.bundleID &&
        lhs.name == rhs.name &&
        lhs.pid == rhs.pid &&
        lhs.isPinned == rhs.isPinned &&
        lhs.isRunning == rhs.isRunning &&
        lhs.isFrontmost == rhs.isFrontmost &&
        lhs.isHidden == rhs.isHidden &&
        lhs.windowCount == rhs.windowCount &&
        lhs.badge == rhs.badge
    }
}

@MainActor
final class AppTracker: ObservableObject {
    @Published private(set) var apps: [TaskbarApp] = []
    @Published private(set) var frontmostApp: NSRunningApplication?

    private let configStore: ConfigStore
    private var seenExtraOrder: [String] = []
    private var iconCache: [String: NSImage] = [:]
    private var nameCache: [String: String] = [:]
    private var badges: [String: String] = [:]
    private var windowCounts: [pid_t: Int] = [:]
    private var pollTimer: Timer?
    private var lastScrollCycleAt: Date = .distantPast
    private var cancellables: Set<AnyCancellable> = []

    init(configStore: ConfigStore) {
        self.configStore = configStore
        observeWorkspace()
        configStore.$config
            .sink { [weak self] _ in self?.rebuildApps() }
            .store(in: &cancellables)
        rebuildApps()
        startPolling()
    }

    func handleLeftClick(on app: TaskbarApp) {
        if app.isFrontmost, let pid = app.pid {
            if !AccessibilityBridge.cycleWindows(pid: pid) {
                AccessibilityBridge.hideApp(pid: pid)
            }
            return
        }

        if let pid = app.pid, let running = NSRunningApplication(processIdentifier: pid) {
            running.unhide()
            running.activate(options: [.activateAllWindows])
            if let url = running.bundleURL {
                let conf = NSWorkspace.OpenConfiguration()
                conf.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: conf)
            }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            let conf = NSWorkspace.OpenConfiguration()
            conf.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: conf)
        }
    }

    func handleMiddleClick(on app: TaskbarApp) {
        if let pid = app.pid, let running = NSRunningApplication(processIdentifier: pid) {
            running.unhide()
            running.activate(options: [.activateAllWindows])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if !AccessibilityBridge.openNewWindow(pid: pid),
                   let url = running.bundleURL {
                    let conf = NSWorkspace.OpenConfiguration()
                    conf.createsNewApplicationInstance = true
                    conf.activates = true
                    NSWorkspace.shared.openApplication(at: url, configuration: conf)
                }
            }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            let conf = NSWorkspace.OpenConfiguration()
            conf.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: conf)
        }
    }

    func handleScroll(on app: TaskbarApp, delta: CGFloat) {
        let now = Date()
        guard now.timeIntervalSince(lastScrollCycleAt) >= 0.22 else { return }
        guard let pid = app.pid, let running = NSRunningApplication(processIdentifier: pid) else { return }
        lastScrollCycleAt = now

        if !app.isFrontmost {
            running.unhide()
            running.activate(options: [.activateAllWindows])
        } else {
            _ = AccessibilityBridge.cycleWindows(pid: pid, reverse: delta > 0)
        }
    }

    func raiseForDragHover(_ app: TaskbarApp) {
        guard let pid = app.pid, let running = NSRunningApplication(processIdentifier: pid) else { return }
        running.unhide()
        running.activate(options: [.activateAllWindows])
    }

    func openFiles(_ urls: [URL], with app: TaskbarApp) {
        guard !urls.isEmpty else { return }
        let appURL: URL? = app.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL }
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
        guard let appURL else { return }
        let conf = NSWorkspace.OpenConfiguration()
        conf.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: conf)
    }

    func moveApp(_ sourceBundleID: String, toSlotOf targetBundleID: String) {
        configStore.movePinnedApp(sourceBundleID, toSlotOf: targetBundleID)
        rebuildApps()
    }

    func openSettings(for app: TaskbarApp) {
        guard let pid = app.pid else { return }
        if let running = NSRunningApplication(processIdentifier: pid) {
            running.unhide()
            running.activate(options: [.activateAllWindows])
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            _ = AccessibilityBridge.openAppSettings(pid: pid)
        }
    }

    func hide(_ app: TaskbarApp) {
        guard let pid = app.pid else { return }
        AccessibilityBridge.hideApp(pid: pid)
    }

    func quit(_ app: TaskbarApp) {
        guard let pid = app.pid, let running = NSRunningApplication(processIdentifier: pid) else { return }
        running.terminate()
    }

    func togglePin(_ app: TaskbarApp) {
        configStore.togglePin(app.bundleID)
        rebuildApps()
    }

    // MARK: - Workspace observation

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in names {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.rebuildApps()
                    self?.refreshBadgesAndWindowsAsync()
                }
            }
        }
    }

    private func startPolling() {
        refreshBadgesAndWindowsAsync()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshBadgesAndWindowsAsync() }
        }
    }

    private func refreshBadgesAndWindowsAsync() {
        let runningPIDs = apps.compactMap(\.pid)
        Task.detached(priority: .utility) {
            let freshBadges = AccessibilityBridge.dockBadges()
            let freshCounts = Self.countNormalWindows(for: runningPIDs)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let changed = (freshBadges != self.badges) || (freshCounts != self.windowCounts)
                guard changed else { return }
                self.badges = freshBadges
                self.windowCounts = freshCounts
                self.rebuildApps()
            }
        }
    }

    nonisolated private static func countNormalWindows(for pids: [pid_t]) -> [pid_t: Int] {
        // Prefer exact AXStandardWindow count (excludes Chrome omnibox popups & hidden helpers)
        if AccessibilityBridge.isTrusted {
            var counts: [pid_t: Int] = [:]
            for pid in pids {
                if let c = AccessibilityBridge.standardWindowCount(for: pid) {
                    counts[pid] = c
                }
            }
            return counts
        }

        // Fallback when Accessibility isn't granted: count on-screen standard-sized layer-0 windows
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        var counts: [pid_t: Int] = [:]
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary else {
                continue
            }
            var rect = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(boundsDict, &rect),
                  rect.width >= 140, rect.height >= 120 else {
                continue
            }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            counts[pid, default: 0] += 1
        }
        return counts
    }

    func rebuildApps() {
        let selfBundle = Bundle.main.bundleIdentifier
        let ignored = Set(configStore.config.ignoredApps)
        let pinned = configStore.config.pinnedApps
        let pinnedSet = Set(pinned)

        let runningRegular = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular &&
            !app.isTerminated &&
            app.bundleIdentifier != nil &&
            app.bundleIdentifier != selfBundle &&
            !ignored.contains(app.bundleIdentifier!)
        }

        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != selfBundle {
            frontmostApp = front
        }
        let frontBundle = frontmostApp?.bundleIdentifier

        var runningByBundle: [String: NSRunningApplication] = [:]
        for app in runningRegular {
            if let bid = app.bundleIdentifier, runningByBundle[bid] == nil {
                runningByBundle[bid] = app
            }
        }

        seenExtraOrder.removeAll { runningByBundle[$0] == nil || pinnedSet.contains($0) }
        for app in runningRegular {
            guard let bid = app.bundleIdentifier, !pinnedSet.contains(bid) else { continue }
            if !seenExtraOrder.contains(bid) {
                seenExtraOrder.append(bid)
            }
        }

        let orderedIDs = pinned + seenExtraOrder
        var result: [TaskbarApp] = []
        result.reserveCapacity(orderedIDs.count)

        for bid in orderedIDs {
            let running = runningByBundle[bid]
            let isPinned = pinnedSet.contains(bid)
            let name = running?.localizedName ?? resolveName(for: bid)
            let icon = resolveIcon(for: bid, running: running)
            let rawBadge = badges[bid]
            let badge: String? = rawBadge.map { $0.count > 3 ? String($0.prefix(2)) + "+" : $0 }
            let wCount = running.map { windowCounts[$0.processIdentifier] ?? 0 } ?? 0

            result.append(TaskbarApp(
                bundleID: bid,
                name: name,
                pid: running?.processIdentifier,
                isPinned: isPinned,
                isRunning: running != nil,
                isFrontmost: bid == frontBundle && running != nil,
                isHidden: running?.isHidden ?? false,
                windowCount: wCount,
                badge: badge,
                icon: icon
            ))
        }

        if result != apps {
            apps = result
        }
    }

    private func resolveName(for bundleID: String) -> String {
        if let cached = nameCache[bundleID] { return cached }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            nameCache[bundleID] = name
            return name
        }
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }

    private func resolveIcon(for bundleID: String, running: NSRunningApplication?) -> NSImage {
        if let cached = iconCache[bundleID] { return cached }
        let img: NSImage
        if let icon = running?.icon {
            img = icon
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            img = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            img = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil) ?? NSImage()
        }
        img.size = NSSize(width: 64, height: 64)
        iconCache[bundleID] = img
        return img
    }
}
