import AppKit
import Foundation

struct TransientSystemIcon: Identifiable, Equatable {
    var id: String { "\(pid):\(index):\(shortName)" }
    let pid: pid_t
    let index: Int
    let shortName: String
    let description: String
    let symbolName: String
}

struct MenuBarAppItem: Identifiable, Equatable {
    var id: String { "\(pid):\(index):\(bundleID)" }
    let pid: pid_t
    let index: Int
    let bundleID: String
    let name: String
    let icon: NSImage

    static func == (lhs: MenuBarAppItem, rhs: MenuBarAppItem) -> Bool {
        lhs.pid == rhs.pid && lhs.index == rhs.index && lhs.bundleID == rhs.bundleID && lhs.name == rhs.name
    }
}

/// Discovers:
/// 1. Transient macOS menu bar items (Focus, Now Playing, Screen Mirroring, Timer, VPN, Bluetooth, etc.)
/// 2. Third-party menu bar apps (Tailscale, Bitwarden, AltTab, etc.) for the Launcher's "Menu Bar Apps" flyout.
@MainActor
final class SystemTrayService: ObservableObject {
    @Published private(set) var transientSystemIcons: [TransientSystemIcon] = []
    @Published private(set) var menuBarApps: [MenuBarAppItem] = []

    private var timer: Timer?
    private var iconCache: [String: NSImage] = [:]

    private let builtInExtraSuffixes: Set<String> = [
        "wifi", "battery", "controlcenter", "clock", "sound"
    ]

    private let ignoredThirdPartyPrefixes = [
        "com.apple.MenuBarAgent",
        "com.apple.ControlCenter",
        "com.apple.campo",
        "com.apple.screencaptureui",
        "org.pqrs."
    ]

    init() {
        refreshNow()
        timer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshNow() }
        }
    }

    func refreshNow() {
        let selfBundle = Bundle.main.bundleIdentifier
        let running = NSWorkspace.shared.runningApplications
            .filter { !$0.isTerminated && $0.bundleIdentifier != selfBundle }

        struct Candidate {
            let pid: pid_t
            let bundleID: String
            let name: String
            let bundleURL: URL?
        }

        let candidates: [Candidate] = running.compactMap { app in
            guard let bid = app.bundleIdentifier else { return nil }
            for prefix in ignoredThirdPartyPrefixes where bid.hasPrefix(prefix) { return nil }
            return Candidate(
                pid: app.processIdentifier,
                bundleID: bid,
                name: app.localizedName ?? bid,
                bundleURL: app.bundleURL
            )
        }

        let builtIns = builtInExtraSuffixes

        Task.detached(priority: .utility) {
            // 1. Transient macOS system icons (MenuBarAgent + ControlCenter)
            let sysPids = AccessibilityBridge.systemMenuBarPIDs()
            let sysExtras = AccessibilityBridge.menuBarExtras(for: sysPids)
                .filter { $0.width > 0 && $0.identifier.hasPrefix("com.apple.menuextra.") }
                .sorted { $0.x < $1.x }

            var sysIcons: [TransientSystemIcon] = []
            for extra in sysExtras {
                let short = String(extra.identifier.dropFirst("com.apple.menuextra.".count))
                if builtIns.contains(short) { continue }
                sysIcons.append(TransientSystemIcon(
                    pid: extra.pid,
                    index: extra.index,
                    shortName: short,
                    description: extra.description.isEmpty ? short : extra.description,
                    symbolName: Self.sfSymbol(for: short)
                ))
            }

            // 2. Third-party menu bar apps
            let pidMap = Dictionary(uniqueKeysWithValues: candidates.map { ($0.pid, $0) })
            let appExtras = AccessibilityBridge.menuBarExtras(for: candidates.map(\.pid))
                .filter { $0.width > 0 }
                .sorted { $0.x < $1.x }

            let appTuples: [(pid_t, Int, String, String, URL?)] = appExtras.compactMap { extra in
                guard let info = pidMap[extra.pid] else { return nil }
                return (extra.pid, extra.index, info.bundleID, info.name, info.bundleURL)
            }

            let finalSysIcons = sysIcons
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.transientSystemIcons != finalSysIcons {
                    self.transientSystemIcons = finalSysIcons
                }
                let items: [MenuBarAppItem] = appTuples.map { pid, idx, bid, name, url in
                    MenuBarAppItem(
                        pid: pid,
                        index: idx,
                        bundleID: bid,
                        name: name,
                        icon: self.icon(for: bid, url: url)
                    )
                }
                if self.menuBarApps != items {
                    self.menuBarApps = items
                }
            }
        }
    }

    func clickSystemIcon(_ item: TransientSystemIcon) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            _ = AccessibilityBridge.pressMenuBarExtra(pid: item.pid, index: item.index)
        }
    }

    func openControlCenter() {
        AccessibilityBridge.pressSystemMenuExtra(suffix: "controlcenter")
    }

    func openNotificationCenter() {
        AccessibilityBridge.pressSystemMenuExtra(suffix: "clock")
    }

    private func icon(for bundleID: String, url: URL?) -> NSImage {
        if let cached = iconCache[bundleID] { return cached }
        let img: NSImage
        if let url {
            img = NSWorkspace.shared.icon(forFile: url.path)
        } else if let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            img = NSWorkspace.shared.icon(forFile: found.path)
        } else {
            img = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil) ?? NSImage()
        }
        img.size = NSSize(width: 24, height: 24)
        iconCache[bundleID] = img
        return img
    }

    nonisolated private static func sfSymbol(for shortName: String) -> String {
        switch shortName {
        case "focusmode": return "moon.fill"
        case "now": return "play.fill"
        case "screen": return "rectangle.on.rectangle"
        case "timer": return "timer"
        case "audiovideo", "faceTime": return "video.fill"
        case "vpn": return "lock.shield"
        case "bluetooth": return "dot.radiowaves.left.and.right"
        case "TimeMachine": return "clock.arrow.circlepath"
        case "keyboard": return "keyboard"
        case "display": return "sun.max.fill"
        case "airdrop": return "airplayaudio"
        case "accessibility": return "accessibility"
        case "hearing": return "ear"
        case "user": return "person.crop.circle"
        case "voice": return "waveform"
        case "musicrecognition": return "music.note"
        case "energy": return "bolt.fill"
        default: return "circle.fill"
        }
    }
}
