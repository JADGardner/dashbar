import SwiftUI

struct WindowPreviewView: View {
    @ObservedObject var service: WindowPreviewService
    @State private var hoveredID: CGWindowID?

    var body: some View {
        PopupChrome {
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
                HStack(alignment: .top, spacing: 8) {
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
                .padding(4)
            }
        }
    }
}

private struct WindowPreviewCard: View {
    let window: WindowThumbnail
    let isHovered: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    private let thumbHeight: CGFloat = 118

    private var cardWidth: CGFloat {
        min(216, max(136, thumbHeight * window.aspectRatio))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(window.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                if isHovered {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 16, height: 16)
                            .background(Color.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close window")
                }
            }
            .frame(height: 16)

            ZStack {
                if let image = window.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: cardWidth, maxHeight: thumbHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: cardWidth, height: thumbHeight * 0.75)
                        .overlay {
                            VStack(spacing: 4) {
                                Image(systemName: "macwindow")
                                    .font(.system(size: 20))
                                    .foregroundStyle(.white.opacity(0.45))
                                Text("Minimized")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                        }
                }
            }
            .frame(width: cardWidth, height: thumbHeight)
        }
        .padding(7)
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
