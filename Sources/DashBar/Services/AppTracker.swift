import AppKit
import Combine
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
    private var badgeTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    init(configStore: ConfigStore) {
        self.configStore = configStore
        observeWorkspace()
        configStore.$config
            .sink { [weak self] _ in self?.rebuildApps() }
            .store(in: &cancellables)
        rebuildApps()
        startBadgePolling()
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
            // If the app has no visible windows (e.g. Finder or closed window), reopen via LaunchServices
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
                Task { @MainActor in self?.rebuildApps() }
            }
        }
    }

    private func startBadgePolling() {
        refreshBadgesAsync()
        badgeTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshBadgesAsync() }
        }
    }

    private func refreshBadgesAsync() {
        Task.detached(priority: .utility) {
            let fresh = AccessibilityBridge.dockBadges()
            await MainActor.run { [weak self] in
                guard let self, fresh != self.badges else { return }
                self.badges = fresh
                self.rebuildApps()
            }
        }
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

        // Preserve stable order of running non-pinned apps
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

            result.append(TaskbarApp(
                bundleID: bid,
                name: name,
                pid: running?.processIdentifier,
                isPinned: isPinned,
                isRunning: running != nil,
                isFrontmost: bid == frontBundle && running != nil,
                isHidden: running?.isHidden ?? false,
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
