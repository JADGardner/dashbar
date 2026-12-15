import SwiftUI

struct WindowPreviewView: View {
    @ObservedObject var service: WindowPreviewService
    @State private var hoveredID: CGWindowID?

    var body: some View {
        PopupChrome(padding: 4) {
            switch service.content {
            case .needsPermission:
                Button {
                    service.requestScreenRecordingPermission()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "record.circle")
                            .foregroundStyle(.orange)
                        Text("Allow Screen Recording for window previews…")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)

            case .windows(let windows):
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(windows) { window in
                        WindowPreviewCard(
                            window: window,
                            isHovered: hoveredID == window.id,
                            onSelect: { service.focus(window: window) },
                            onClose: { service.closeWindow(window) }
                        )
                        .onHover { over in
                            hoveredID = over ? window.id : (hoveredID == window.id ? nil : hoveredID)
                        }
                    }
                }
            }
        }
    }
}

private struct WindowPreviewCard: View {
    let window: WindowThumbnail
    let isHovered: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    private let maxThumbWidth: CGFloat = 220
    private let maxThumbHeight: CGFloat = 128

    /// Exact fitted thumbnail dimensions so there are no empty letterbox/pillarbox margins.
    private var thumbSize: CGSize {
        let ratio = max(0.5, min(2.4, window.aspectRatio))
        if maxThumbWidth / ratio <= maxThumbHeight {
            return CGSize(width: maxThumbWidth.rounded(), height: (maxThumbWidth / ratio).rounded())
        } else {
            return CGSize(width: (maxThumbHeight * ratio).rounded(), height: maxThumbHeight.rounded())
        }
    }

    private var cardContentWidth: CGFloat {
        max(120, thumbSize.width)
    }

    var body: some View {
        let size = thumbSize
        VStack(alignment: .center, spacing: 5) {
            HStack(spacing: 4) {
                Text(window.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                if isHovered {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 15, height: 15)
                            .background(Color.white.opacity(0.2), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close window")
                }
            }
            .frame(width: cardContentWidth, height: 15)

            if let image = window.image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: size.width, height: min(size.height, 84))
                    .overlay {
                        VStack(spacing: 3) {
                            Image(systemName: "macwindow")
                                .font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.45))
                            Text("Minimized")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
            }
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? Color.white.opacity(0.14) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(isHovered ? Color.white.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
