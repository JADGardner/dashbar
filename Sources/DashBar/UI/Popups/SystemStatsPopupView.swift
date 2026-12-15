import AppKit
import SwiftUI

struct SystemStatsPopupView: View {
    @ObservedObject var stats: SystemStatsService
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PopupSectionHeader(title: "SYSTEM")

            StatBarRow(
                label: "CPU",
                valueText: "\(stats.cpuPercent)%",
                fraction: Double(stats.cpuPercent) / 100.0,
                tint: stats.cpuPercent >= 80 ? .orange : Color(red: 0.48, green: 0.64, blue: 0.97)
            )

            StatBarRow(
                label: "Memory",
                valueText: String(format: "%.1f / %.0f GB", stats.usedMemoryGB, stats.totalMemoryGB),
                fraction: Double(stats.memoryPercent) / 100.0,
                tint: stats.memoryPercent >= 85 ? .orange : Color(red: 0.35, green: 0.80, blue: 0.58)
            )

            PopupDivider()

            PopupRowButton(title: "Open Activity Monitor", systemImage: "waveform.path.ecg") {
                onClose()
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        }
        .frame(width: 236)
    }
}

private struct StatBarRow: View {
    let label: String
    let valueText: String
    let fraction: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                Spacer()
                Text(valueText)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule().fill(tint).frame(width: max(4, g.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(height: 5)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
    }
}
