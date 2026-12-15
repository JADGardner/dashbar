import CoreWLAN
import Foundation
import SystemConfiguration

@MainActor
final class NetworkService: ObservableObject {
    @Published private(set) var isWifiOn: Bool = false
    @Published private(set) var isConnected: Bool = false
    @Published private(set) var ipAddress: String?
    @Published private(set) var interfaceName: String = "en0"

    private var timer: Timer?

    var symbolName: String {
        if !isWifiOn { return "wifi.slash" }
        return isConnected ? "wifi" : "wifi.exclamationmark"
    }

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        let iface = CWWiFiClient.shared().interface()
        let ifName = iface?.interfaceName ?? "en0"
        interfaceName = ifName
        let powerOn = iface?.powerOn() ?? false
        isWifiOn = powerOn

        let ip = Self.ipv4Address(for: ifName)
        ipAddress = ip
        isConnected = powerOn && ip != nil
    }

    func toggleWifi() {
        let nextPower = !isWifiOn
        let iface = CWWiFiClient.shared().interface()
        if let iface {
            try? iface.setPower(nextPower)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refresh()
        }
    }

    private static func ipv4Address(for targetInterface: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let iface = current.pointee
            let name = String(cString: iface.ifa_name)
            if name == targetInterface,
               let addr = iface.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: hostname)
                }
            }
            ptr = iface.ifa_next
        }
        return nil
    }
}
