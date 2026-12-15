import AppKit
import SwiftUI

struct BluetoothPopupView: View {
    @ObservedObject var bluetooth: BluetoothService
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PopupSectionHeader(title: "BLUETOOTH DEVICES")

            if bluetooth.connectedDevices.isEmpty {
                Text("No connected devices")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.48))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            } else {
                ForEach(bluetooth.connectedDevices) { dev in
                    HStack(spacing: 8) {
                        Image(systemName: dev.isAudioDevice ? "airpodspro" : "dot.radiowaves.left.and.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 18)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(dev.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            if let l = dev.leftPercent, let r = dev.rightPercent {
                                let caseStr = dev.casePercent.map { " · Case \($0)%" } ?? ""
                                Text("L \(l)% · R \(r)%\(caseStr)")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }

                        Spacer()

                        if let pct = dev.primaryPercent {
                            Text("\(pct)%")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(pct <= 20 ? .orange : .white.opacity(0.75))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }
            }

            PopupDivider()

            PopupRowButton(title: "Bluetooth Settings…", systemImage: "gearshape") {
                onClose()
                if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .frame(width: 248)
    }
}
