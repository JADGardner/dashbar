import Foundation
import IOKit.ps

@MainActor
final class BatteryService: ObservableObject {
    @Published private(set) var hasBattery: Bool = false
    @Published private(set) var percentage: Int = 100
    @Published private(set) var isCharging: Bool = false
    @Published private(set) var onACPower: Bool = false
    @Published private(set) var timeSummary: String = ""

    private var timer: Timer?

    var symbolName: String {
        if isCharging { return "battery.100percent.bolt" }
        switch percentage {
        case 85...100: return "battery.100percent"
        case 60..<85: return "battery.75percent"
        case 35..<60: return "battery.50percent"
        case 12..<35: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            hasBattery = false
            return
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey as String] as? String) == (kIOPSInternalBatteryType as String) else {
                continue
            }

            hasBattery = true
            let current = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            percentage = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))

            let state = desc[kIOPSPowerSourceStateKey as String] as? String ?? ""
            onACPower = (state == kIOPSACPowerValue as String)
            isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let isCharged = (desc[kIOPSIsChargedKey as String] as? Bool) ?? false

            if onACPower {
                if isCharged || percentage >= 100 {
                    timeSummary = "Fully charged"
                } else if !isCharging {
                    timeSummary = "Not charging"
                } else if let mins = desc[kIOPSTimeToFullChargeKey as String] as? Int, mins > 0 {
                    timeSummary = formatMinutes(mins) + " until full"
                } else {
                    timeSummary = "Charging"
                }
            } else {
                if let mins = desc[kIOPSTimeToEmptyKey as String] as? Int, mins > 0 {
                    timeSummary = formatMinutes(mins) + " remaining"
                } else {
                    timeSummary = "Calculating time remaining…"
                }
            }
            return
        }
        hasBattery = false
    }

    private func formatMinutes(_ total: Int) -> String {
        let h = total / 60
        let m = total % 60
        return h > 0 ? "\(h) h \(m) min" : "\(m) min"
    }
}
