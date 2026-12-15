import Foundation
import IOBluetooth
import IOKit

struct BluetoothDeviceInfo: Identifiable, Equatable {
    var id: String { address }
    let name: String
    let address: String
    let batteryPercent: Int?
    let leftPercent: Int?
    let rightPercent: Int?
    let casePercent: Int?

    var primaryPercent: Int? {
        if let batteryPercent { return batteryPercent }
        let earbuds = [leftPercent, rightPercent].compactMap { $0 }
        return earbuds.min()
    }

    var isAudioDevice: Bool {
        let lower = name.lowercased()
        return leftPercent != nil || rightPercent != nil || lower.contains("airpods") || lower.contains("buds") || lower.contains("headphone") || lower.contains("beats")
    }
}

/// Discovers connected Bluetooth devices via IOBluetooth and reads battery levels from IORegistry.
@MainActor
final class BluetoothService: ObservableObject {
    @Published private(set) var connectedDevices: [BluetoothDeviceInfo] = []

    private let configStore: ConfigStore
    private var timer: Timer?

    /// Highlight device for the compact bar indicator (prefers AirPods/audio or lowest battery device).
    var featuredDevice: BluetoothDeviceInfo? {
        connectedDevices.first(where: { $0.isAudioDevice && $0.primaryPercent != nil })
            ?? connectedDevices.filter({ $0.primaryPercent != nil }).min(by: { ($0.primaryPercent ?? 100) < ($1.primaryPercent ?? 100) })
            ?? connectedDevices.first
    }

    init(configStore: ConfigStore) {
        self.configStore = configStore
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard configStore.config.showBluetoothBattery else { return }
        Task.detached(priority: .utility) {
            let batteries = Self.readIORegistryBatteries()
            let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
            var list: [BluetoothDeviceInfo] = []

            for dev in paired where dev.isConnected() {
                let name = dev.name ?? "Bluetooth Device"
                let addr = (dev.addressString ?? "").lowercased()
                let normAddr = addr.replacingOccurrences(of: "-", with: ":")
                let b = batteries[normAddr] ?? batteries[name.lowercased()]
                list.append(BluetoothDeviceInfo(
                    name: name,
                    address: addr,
                    batteryPercent: b?.main,
                    leftPercent: b?.left,
                    rightPercent: b?.right,
                    casePercent: b?.casePct
                ))
            }

            let finalList = list
            await MainActor.run { [weak self] in
                guard let self, self.connectedDevices != finalList else { return }
                self.connectedDevices = finalList
            }
        }
    }

    private struct BatteryReading {
        var main: Int?
        var left: Int?
        var right: Int?
        var casePct: Int?
    }

    nonisolated private static func readIORegistryBatteries() -> [String: BatteryReading] {
        var map: [String: BatteryReading] = [:]
        let classes = ["AppleDeviceManagementHIDEventService", "IOBluetoothDevice"]
        for cls in classes {
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = propsRef?.takeRetainedValue() as? [String: Any] else {
                    continue
                }
                let main = (dict["BatteryPercent"] as? NSNumber)?.intValue
                let left = (dict["BatteryPercentLeft"] as? NSNumber)?.intValue
                let right = (dict["BatteryPercentRight"] as? NSNumber)?.intValue
                let casePct = (dict["BatteryPercentCase"] as? NSNumber)?.intValue
                guard main != nil || left != nil || right != nil || casePct != nil else { continue }

                let reading = BatteryReading(main: main, left: left, right: right, casePct: casePct)
                if let addr = (dict["DeviceAddress"] as? String)?.lowercased() {
                    map[addr.replacingOccurrences(of: "-", with: ":")] = reading
                }
                if let product = (dict["Product"] as? String)?.lowercased() {
                    map[product] = reading
                }
            }
        }
        return map
    }
}
