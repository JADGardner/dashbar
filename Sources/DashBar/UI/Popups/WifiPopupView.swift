import AppKit
import SwiftUI

struct WifiPopupView: View {
    @ObservedObject var network: NetworkService
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: network.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 18)
                Text(network.isWifiOn ? "Wi-Fi: On" : "Wi-Fi: Off")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            HStack(spacing: 8) {
                Image(systemName: "network")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 18)
                Text("IP: \(network.ipAddress ?? "Not connected")")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)

            PopupDivider()

            PopupRowButton(
                title: network.isWifiOn ? "Turn Wi-Fi Off" : "Turn Wi-Fi On",
                systemImage: "power"
            ) {
                network.toggleWifi()
                onClose()
            }

            PopupRowButton(title: "Wi-Fi Settings…", systemImage: "gearshape") {
                onClose()
                if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") {
                    NSWorkspace.shared.open(url)
                }
            }

            PopupRowButton(title: "Network Settings…", systemImage: "globe") {
                onClose()
                if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .frame(width: 240)
    }
}
