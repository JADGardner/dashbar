import SwiftUI

struct PrivacyPopupView: View {
    @ObservedObject var privacy: PrivacyMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PopupSectionHeader(title: "PRIVACY")

            HStack(spacing: 8) {
                Circle()
                    .fill(privacy.micInUse ? Color.orange : Color.white.opacity(0.2))
                    .frame(width: 8, height: 8)
                Text("Microphone: \(privacy.micApps.isEmpty ? "Not in use" : privacy.micApps.joined(separator: ", "))")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 10)

            HStack(spacing: 8) {
                Circle()
                    .fill(privacy.cameraInUse ? Color.green : Color.white.opacity(0.2))
                    .frame(width: 8, height: 8)
                Text("Camera: \(privacy.cameraInUse ? "In use" : "Off")")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .frame(width: 240)
    }
}
