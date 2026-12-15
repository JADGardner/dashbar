import AppKit
import Foundation

struct InstalledApp: Identifiable, Equatable {
    var id: String { url.path }
    let name: String
    let url: URL
    let icon: NSImage

    static func == (lhs: InstalledApp, rhs: InstalledApp) -> Bool {
        lhs.url == rhs.url && lhs.name == rhs.name
    }
}

/// Scans standard macOS Application directories and provides fast fuzzy search for the Launcher.
@MainActor
final class AppSearchService: ObservableObject {
    @Published private(set) var apps: [InstalledApp] = []

    private var lastScan: Date = .distantPast

    init() {
        refreshIfNeeded()
    }

    func refreshIfNeeded(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastScan) > 60 else { return }
        lastScan = Date()

        Task.detached(priority: .utility) {
            let roots: [URL] = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
            ]

            var seenPaths: Set<String> = []
            var found: [(name: String, url: URL)] = []
            let fm = FileManager.default

            for root in roots {
                guard let entries = try? fm.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for entry in entries {
                    if entry.pathExtension.lowercased() == "app" {
                        let resolved = entry.resolvingSymlinksInPath()
                        if seenPaths.insert(resolved.path).inserted {
                            let name = fm.displayName(atPath: entry.path)
                                .replacingOccurrences(of: ".app", with: "")
                            found.append((name, entry))
                        }
                    }
                }
            }

            found.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

            let finalFound = found
            await MainActor.run { [weak self] in
                guard let self else { return }
                let loaded: [InstalledApp] = finalFound.map { item in
                    let icon = NSWorkspace.shared.icon(forFile: item.url.path)
                    icon.size = NSSize(width: 24, height: 24)
                    return InstalledApp(name: item.name, url: item.url, icon: icon)
                }
                self.apps = loaded
            }
        }
    }

    func search(_ query: String, limit: Int = 8) -> [InstalledApp] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        var scored: [(score: Int, app: InstalledApp)] = []
        for app in apps {
            let lower = app.name.lowercased()
            if let score = Self.fuzzyScore(query: q, target: lower) {
                scored.append((score, app))
            }
        }
        scored.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending
        }
        return Array(scored.prefix(limit).map(\.app))
    }

    func launch(_ app: InstalledApp) {
        let conf = NSWorkspace.OpenConfiguration()
        conf.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: conf)
    }

    private static func fuzzyScore(query: String, target: String) -> Int? {
        if target == query { return 1000 }
        if target.hasPrefix(query) { return 800 - target.count }
        if let range = target.range(of: query) {
            let offset = target.distance(from: target.startIndex, to: range.lowerBound)
            return 500 - offset * 4 - target.count
        }
        // Subsequence match with word-boundary bonus
        var tIdx = target.startIndex
        var score = 200
        var prevMatched = false
        for ch in query {
            var matched = false
            while tIdx < target.endIndex {
                if target[tIdx] == ch {
                    if prevMatched { score += 15 }
                    if tIdx == target.startIndex || target[target.index(before: tIdx)] == " " {
                        score += 20
                    }
                    tIdx = target.index(after: tIdx)
                    matched = true
                    prevMatched = true
                    break
                }
                prevMatched = false
                tIdx = target.index(after: tIdx)
            }
            if !matched { return nil }
        }
        return score - target.count
    }
}
