import AppKit
import Foundation

enum BarPosition: String, Codable, CaseIterable, Equatable {
    case top
    case bottom

    var displayName: String {
        switch self {
        case .top: return "Top"
        case .bottom: return "Bottom"
        }
    }
}

struct WorldClockConfig: Codable, Equatable, Identifiable {
    var id: String { "\(label)|\(timeZone)" }
    var label: String
    var timeZone: String
}

struct DashBarConfig: Codable, Equatable {
    var barPosition: BarPosition = .top
    var barHeight: Double = 30
    var hideNativeMenuBar: Bool = true
    var autoHideInFullscreen: Bool = true
    var showAppMenus: Bool = true
    var showWindowPreviews: Bool = true
    var showNowPlaying: Bool = true
    var showCaffeine: Bool = true
    var showSystemStats: Bool = false
    var showBluetoothBattery: Bool = false
    var previewDelaySeconds: Double = 0.28
    var pinnedApps: [String] = [
        "com.apple.finder"
    ]
    var ignoredApps: [String] = [
        "io.tailscale.ipn.macsys"
    ]
    var worldClocks: [WorldClockConfig] = [
        WorldClockConfig(label: "UTC", timeZone: "UTC")
    ]
    /// Per-display scale keyed by CGDisplay UUID string (1.0 = default, e.g. 1.1 = 110%).
    var displayScales: [String: Double] = [:]
    /// Optional custom PNG/SVG/ICNS path for the launcher button; uses SF Symbol if nil/missing.
    var launcherIconPath: String? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DashBarConfig()
        barPosition = try c.decodeIfPresent(BarPosition.self, forKey: .barPosition) ?? d.barPosition
        barHeight = try c.decodeIfPresent(Double.self, forKey: .barHeight) ?? d.barHeight
        hideNativeMenuBar = try c.decodeIfPresent(Bool.self, forKey: .hideNativeMenuBar) ?? d.hideNativeMenuBar
        autoHideInFullscreen = try c.decodeIfPresent(Bool.self, forKey: .autoHideInFullscreen) ?? d.autoHideInFullscreen
        showAppMenus = try c.decodeIfPresent(Bool.self, forKey: .showAppMenus) ?? d.showAppMenus
        showWindowPreviews = try c.decodeIfPresent(Bool.self, forKey: .showWindowPreviews) ?? d.showWindowPreviews
        showNowPlaying = try c.decodeIfPresent(Bool.self, forKey: .showNowPlaying) ?? d.showNowPlaying
        showCaffeine = try c.decodeIfPresent(Bool.self, forKey: .showCaffeine) ?? d.showCaffeine
        showSystemStats = try c.decodeIfPresent(Bool.self, forKey: .showSystemStats) ?? d.showSystemStats
        showBluetoothBattery = try c.decodeIfPresent(Bool.self, forKey: .showBluetoothBattery) ?? d.showBluetoothBattery
        previewDelaySeconds = try c.decodeIfPresent(Double.self, forKey: .previewDelaySeconds) ?? d.previewDelaySeconds
        pinnedApps = try c.decodeIfPresent([String].self, forKey: .pinnedApps) ?? d.pinnedApps
        ignoredApps = try c.decodeIfPresent([String].self, forKey: .ignoredApps) ?? d.ignoredApps
        worldClocks = try c.decodeIfPresent([WorldClockConfig].self, forKey: .worldClocks) ?? d.worldClocks
        displayScales = try c.decodeIfPresent([String: Double].self, forKey: .displayScales) ?? d.displayScales
        launcherIconPath = try c.decodeIfPresent(String.self, forKey: .launcherIconPath)
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: DashBarConfig

    let configURL: URL

    var shouldSuppressNativeMenuBar: Bool {
        config.barPosition == .top && config.hideNativeMenuBar
    }

    init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/dashbar", isDirectory: true)
        self.configURL = dir.appendingPathComponent("config.json")

        if let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(DashBarConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = Self.defaultConfigMigratedFromSketchyBar()
            save()
        }
    }

    func save() {
        let dir = configURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    func scale(forDisplayUUID uuid: String?) -> Double {
        guard let uuid else { return 1.0 }
        let raw = config.displayScales[uuid]
            ?? config.displayScales.first(where: { $0.key.caseInsensitiveCompare(uuid) == .orderedSame })?.value
            ?? 1.0
        return min(max(raw, 0.85), 2.5)
    }

    func setScale(_ scale: Double, forDisplayUUID uuid: String) {
        let clamped = min(max(scale, 0.85), 2.5)
        if abs(clamped - 1.0) < 0.005 {
            config.displayScales.removeValue(forKey: uuid)
        } else {
            config.displayScales[uuid] = (clamped * 100).rounded() / 100
        }
        save()
    }

    func isPinned(_ bundleID: String) -> Bool {
        config.pinnedApps.contains(bundleID)
    }

    func togglePin(_ bundleID: String) {
        if let idx = config.pinnedApps.firstIndex(of: bundleID) {
            config.pinnedApps.remove(at: idx)
        } else {
            config.pinnedApps.append(bundleID)
        }
        save()
    }

    /// Reorders a pinned app, or drags a running app into the pinned zone to pin it at that slot.
    func movePinnedApp(_ sourceBundleID: String, toSlotOf targetBundleID: String) {
        guard sourceBundleID != targetBundleID else { return }
        var pins = config.pinnedApps

        let sourceIndex = pins.firstIndex(of: sourceBundleID)
        let targetIndex = pins.firstIndex(of: targetBundleID)

        if let sIdx = sourceIndex, let tIdx = targetIndex {
            pins.remove(at: sIdx)
            let insertAt = min(tIdx, pins.count)
            pins.insert(sourceBundleID, at: insertAt)
        } else if sourceIndex == nil, let tIdx = targetIndex {
            // Dragged an unpinned running app onto a pinned app → pin it at that position
            pins.insert(sourceBundleID, at: tIdx)
        } else if let sIdx = sourceIndex, targetIndex == nil {
            // Dragged a pinned app to the end of the pinned zone
            pins.remove(at: sIdx)
            pins.append(sourceBundleID)
        } else {
            return
        }

        if pins != config.pinnedApps {
            config.pinnedApps = pins
            save()
        }
    }

    /// On first launch, if the user previously configured SketchyBar dotfiles,
    /// import their pinned apps, world clocks, display scales, and launcher icon seamlessly.
    private static func defaultConfigMigratedFromSketchyBar() -> DashBarConfig {
        var cfg = DashBarConfig()
        let sketchyDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/sketchybar", isDirectory: true)

        if let text = try? String(contentsOf: sketchyDir.appendingPathComponent("pinned.txt"), encoding: .utf8) {
            let pins = text
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            if !pins.isEmpty { cfg.pinnedApps = pins }
        }

        if let text = try? String(contentsOf: sketchyDir.appendingPathComponent("clocks.txt"), encoding: .utf8) {
            let clocks: [WorldClockConfig] = text
                .split(whereSeparator: \.isNewline)
                .compactMap { line -> WorldClockConfig? in
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
                    let parts = trimmed.split(separator: "|", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                    guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
                    return WorldClockConfig(label: parts[0], timeZone: parts[1])
                }
            if !clocks.isEmpty { cfg.worldClocks = clocks }
        }

        if let text = try? String(contentsOf: sketchyDir.appendingPathComponent("display_scales.txt"), encoding: .utf8) {
            var scales: [String: Double] = [:]
            for line in text.split(whereSeparator: \.isNewline) {
                let clean = line.split(separator: "#", maxSplits: 1).first.map(String.init) ?? ""
                let parts = clean.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let val = Double(parts[1]), val >= 0.85, val <= 2.5 {
                    scales[String(parts[0])] = val
                }
            }
            if !scales.isEmpty { cfg.displayScales = scales }
        }

        let blackMesa = sketchyDir.appendingPathComponent("icons/black-mesa.png")
        if FileManager.default.fileExists(atPath: blackMesa.path) {
            cfg.launcherIconPath = blackMesa.path
        }

        return cfg
    }
}
