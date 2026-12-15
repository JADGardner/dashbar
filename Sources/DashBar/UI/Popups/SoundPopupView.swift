import AppKit
import SwiftUI

struct SoundPopupView: View {
    @ObservedObject var audio: AudioService
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: audio.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 18)

                Slider(
                    value: Binding(
                        get: { audio.isMuted ? 0 : audio.volume },
                        set: { audio.setVolume($0) }
                    ),
                    in: 0...1
                )
                .tint(Color(red: 0.48, green: 0.64, blue: 0.97))

                Text("\(Int((audio.isMuted ? 0 : audio.volume) * 100))%")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            PopupRowButton(
                title: audio.isMuted ? "Unmute" : "Mute",
                systemImage: audio.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill"
            ) {
                audio.toggleMute()
            }

            if !audio.outputDevices.isEmpty {
                PopupDivider()
                PopupSectionHeader(title: "OUTPUT")
                ForEach(audio.outputDevices) { device in
                    PopupRowButton(
                        title: device.name,
                        systemImage: device.isDefault ? "checkmark" : "speaker.wave.2"
                    ) {
                        audio.selectOutputDevice(device)
                    }
                }
            }

            PopupDivider()
            PopupRowButton(title: "Sound Settings…", systemImage: "gearshape") {
                onClose()
                if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .frame(width: 248)
    }
}
