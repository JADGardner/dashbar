import AppKit
import SwiftUI

struct BatteryPopupView: View {
    @ObservedObject var battery: BatteryService
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: battery.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(battery.isCharging ? Color.green : Color.white.opacity(0.9))
                    .frame(width: 18)
                Text("\(battery.percentage)% · \(battery.onACPower ? "Power Adapter" : "Battery")")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            if !battery.timeSummary.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 18)
                    Text(battery.timeSummary)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
            }

            PopupDivider()

            PopupRowButton(title: "Battery Settings…", systemImage: "gearshape") {
                onClose()
                if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }

            PopupRowButton(title: "Energy Use (Activity Monitor)…", systemImage: "bolt.fill") {
                onClose()
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        }
        .frame(width: 248)
    }
}
