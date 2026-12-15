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
        "wifi", "battery", "controlcenter", "clock", "sound",
        "bentobox", "spotlight", "siri", "screenrecording"
    ]

    private var loggedUnknownExtras: Set<String> = []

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
            var unknownExtras: [(String, String)] = []
            for extra in sysExtras {
                let short = String(extra.identifier.dropFirst("com.apple.menuextra.".count))
                if builtIns.contains(short.lowercased()) || builtIns.contains(short) { continue }
                let (sym, known) = Self.sfSymbol(for: short)
                if !known { unknownExtras.append((short, extra.description)) }
                sysIcons.append(TransientSystemIcon(
                    pid: extra.pid,
                    index: extra.index,
                    shortName: short,
                    description: extra.description.isEmpty ? short : extra.description,
                    symbolName: sym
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
            let finalUnknowns = unknownExtras
            await MainActor.run { [weak self] in
                guard let self else { return }
                for (short, desc) in finalUnknowns where self.loggedUnknownExtras.insert(short).inserted {
                    fputs("DashBar: unmapped macOS menuextra '\(short)' (desc='\(desc)')\n", stderr)
                }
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

    nonisolated private static func sfSymbol(for shortName: String) -> (String, Bool) {
        let normalized = shortName.lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        switch normalized {
        case "focusmode", "focus": return ("moon.fill", true)
        case "now", "nowplaying": return ("play.fill", true)
        case "screen", "screenmirroring", "airplay": return ("rectangle.on.rectangle", true)
        case "timer": return ("timer", true)
        case "audiovideo", "facetime": return ("video.fill", true)
        case "vpn": return ("lock.shield", true)
        case "bluetooth": return ("dot.radiowaves.left.and.right", true)
        case "timemachine": return ("clock.arrow.circlepath", true)
        case "keyboard", "textinput", "input": return ("keyboard", true)
        case "display": return ("sun.max.fill", true)
        case "airdrop": return ("airplayaudio", true)
        case "accessibility": return ("accessibility", true)
        case "hearing": return ("ear", true)
        case "user": return ("person.crop.circle", true)
        case "voice": return ("waveform", true)
        case "musicrecognition": return ("music.note", true)
        case "energy": return ("bolt.fill", true)
        case "weather": return ("cloud.sun.fill", true)
        case "stagemanager", "stage": return ("macwindow.on.rectangle", true)
        case "screentime": return ("hourglass", true)
        default: return ("circle.fill", false)
        }
    }
}
