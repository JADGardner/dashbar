import SwiftUI

struct CaffeinePopupView: View {
    @ObservedObject var caffeine: CaffeineService
    let onClose: () -> Void

    private let presets: [(label: String, seconds: TimeInterval?)] = [
        ("15 minutes", 15 * 60),
        ("30 minutes", 30 * 60),
        ("1 hour", 60 * 60),
        ("2 hours", 2 * 60 * 60),
        ("Indefinitely", nil)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: caffeine.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(caffeine.isActive ? Color(red: 1.0, green: 0.72, blue: 0.28) : Color.white.opacity(0.7))
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(caffeine.isActive ? "Keep Awake: On" : "Keep Awake: Off")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                    if caffeine.isActive {
                        Text(caffeine.remainingText.map { "\($0) remaining" } ?? "Indefinitely")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            if caffeine.isActive {
                PopupDivider()
                PopupRowButton(title: "Turn Off", systemImage: "moon.zzz.fill") {
                    caffeine.disable()
                    onClose()
                }
            }

            PopupDivider()
            PopupSectionHeader(title: "STAY AWAKE FOR")

            ForEach(presets, id: \.label) { preset in
                PopupRowButton(
                    title: preset.label,
                    systemImage: preset.seconds == nil ? "infinity" : "timer"
                ) {
                    caffeine.enable(duration: preset.seconds)
                    onClose()
                }
            }
        }
        .frame(width: 224)
    }
}
