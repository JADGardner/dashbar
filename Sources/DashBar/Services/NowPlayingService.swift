import AppKit
import CPrivateBridge
import Foundation

struct NowPlayingInfo: Equatable {
    let title: String
    let artist: String
    let album: String
    let isPlaying: Bool
    let sourceApp: String
}

/// Tracks currently playing media via MediaRemote (with lightweight Music/Spotify fallback
/// when MediaRemote is restricted) and provides play/pause/skip controls.
@MainActor
final class NowPlayingService: ObservableObject {
    @Published private(set) var current: NowPlayingInfo?

    private var timer: Timer?
    private let configStore: ConfigStore

    init(configStore: ConfigStore) {
        self.configStore = configStore
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func togglePlayPause() {
        if !db_media_send_command(2) {
            runAppMediaCommand("playpause")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.poll() }
    }

    func nextTrack() {
        if !db_media_send_command(4) {
            runAppMediaCommand("next track")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.poll() }
    }

    func previousTrack() {
        if !db_media_send_command(5) {
            runAppMediaCommand("previous track")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.poll() }
    }

    private func poll() {
        guard configStore.config.showNowPlaying else {
            if current != nil { current = nil }
            return
        }

        Task.detached(priority: .utility) {
            let info = await Self.fetchMediaRemoteInfo() ?? Self.fetchFallbackPlayerInfo()
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.current != info {
                    self.current = info
                }
            }
        }
    }

    private func runAppMediaCommand(_ command: String) {
        let appName = current?.sourceApp ?? "Music"
        guard appName == "Spotify" || appName == "Music" else { return }
        let src = "tell application \"\(appName)\" to \(command)"
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            NSAppleScript(source: src)?.executeAndReturnError(&err)
        }
    }

    nonisolated private static func fetchMediaRemoteInfo() async -> NowPlayingInfo? {
        await withCheckedContinuation { continuation in
            final class Box: @unchecked Sendable {
                let continuation: CheckedContinuation<NowPlayingInfo?, Never>
                var resumed = false
                let lock = NSLock()
                init(_ c: CheckedContinuation<NowPlayingInfo?, Never>) { self.continuation = c }
                func finish(_ value: NowPlayingInfo?) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(returning: value)
                }
            }
            let box = Box(continuation)
            let ptr = Unmanaged.passRetained(box).toOpaque()

            // Timeout guard so MediaRemote never stalls
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.8) {
                box.finish(nil)
            }

            db_media_get_now_playing_info({ dictRef, ctx in
                guard let ctx else { return }
                let box = Unmanaged<Box>.fromOpaque(ctx).takeRetainedValue()
                guard let dict = dictRef as? [String: Any],
                      let title = dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String,
                      !title.isEmpty else {
                    box.finish(nil)
                    return
                }
                let artist = dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? ""
                let album = dict["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? ""
                let rate = (dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0
                let isPlaying = rate > 0.01
                if !isPlaying {
                    box.finish(nil)
                    return
                }
                box.finish(NowPlayingInfo(
                    title: title,
                    artist: artist,
                    album: album,
                    isPlaying: isPlaying,
                    sourceApp: "Media"
                ))
            }, ptr)
        }
    }

    nonisolated private static func fetchFallbackPlayerInfo() -> NowPlayingInfo? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let players: [(bundleID: String, appName: String)] = [
            ("com.spotify.client", "Spotify"),
            ("com.apple.Music", "Music")
        ]
        for (bid, appName) in players where running.contains(bid) {
            let script = """
            tell application "\(appName)"
                if player state is playing then
                    set t to name of current track
                    set a to artist of current track
                    set al to album of current track
                    return t & "\t" & a & "\t" & al
                end if
            end tell
            """
            var err: NSDictionary?
            if let res = NSAppleScript(source: script)?.executeAndReturnError(&err).stringValue,
               !res.isEmpty {
                let parts = res.components(separatedBy: "\t")
                let title = parts.first ?? ""
                guard !title.isEmpty else { continue }
                return NowPlayingInfo(
                    title: title,
                    artist: parts.count > 1 ? parts[1] : "",
                    album: parts.count > 2 ? parts[2] : "",
                    isPlaying: true,
                    sourceApp: appName
                )
            }
        }
        return nil
    }
}
