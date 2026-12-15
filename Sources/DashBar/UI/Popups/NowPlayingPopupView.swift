import SwiftUI

struct NowPlayingPopupView: View {
    @ObservedObject var nowPlaying: NowPlayingService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let info = nowPlaying.current {
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(2)
                    if !info.artist.isEmpty {
                        Text(info.artist)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    if !info.album.isEmpty {
                        Text(info.album)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)

                PopupDivider()

                HStack(spacing: 18) {
                    Spacer()
                    MediaControlButton(symbol: "backward.fill") { nowPlaying.previousTrack() }
                    MediaControlButton(symbol: info.isPlaying ? "pause.fill" : "play.fill", size: 17) {
                        nowPlaying.togglePlayPause()
                    }
                    MediaControlButton(symbol: "forward.fill") { nowPlaying.nextTrack() }
                    Spacer()
                }
                .padding(.vertical, 4)
            } else {
                Text("Nothing playing")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(10)
            }
        }
        .frame(width: 244)
    }
}

private struct MediaControlButton: View {
    let symbol: String
    var size: CGFloat = 14
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 32, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Color.white.opacity(0.18) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
