import Darwin
import Foundation

/// Lightweight native Mach kernel CPU & RAM monitor (zero subprocesses).
@MainActor
final class SystemStatsService: ObservableObject {
    @Published private(set) var cpuPercent: Int = 0
    @Published private(set) var usedMemoryGB: Double = 0
    @Published private(set) var totalMemoryGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
    @Published private(set) var memoryPercent: Int = 0

    private let configStore: ConfigStore
    private var timer: Timer?
    private var prevUser: UInt64 = 0
    private var prevSystem: UInt64 = 0
    private var prevIdle: UInt64 = 0
    private var prevNice: UInt64 = 0
    private var hasPrevCPU = false

    init(configStore: ConfigStore) {
        self.configStore = configStore
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func sample() {
        guard configStore.config.showSystemStats else { return }
        sampleCPU()
        sampleMemory()
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return }

        let user = UInt64(info.cpu_ticks.0)
        let sys = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)

        if hasPrevCPU {
            let dUser = user &- prevUser
            let dSys = sys &- prevSystem
            let dIdle = idle &- prevIdle
            let dNice = nice &- prevNice
            let total = dUser + dSys + dIdle + dNice
            if total > 0 {
                let busy = Double(dUser + dSys + dNice) / Double(total)
                cpuPercent = min(100, max(0, Int((busy * 100.0).rounded())))
            }
        }
        prevUser = user
        prevSystem = sys
        prevIdle = idle
        prevNice = nice
        hasPrevCPU = true
    }

    private func sampleMemory() {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return }

        let pageSize = UInt64(vm_kernel_page_size)
        let active = UInt64(vmStats.active_count)
        let wired = UInt64(vmStats.wire_count)
        let compressed = UInt64(vmStats.compressor_page_count)
        let usedBytes = (active + wired + compressed) * pageSize
        let totalBytes = ProcessInfo.processInfo.physicalMemory

        usedMemoryGB = Double(usedBytes) / 1_073_741_824.0
        totalMemoryGB = Double(totalBytes) / 1_073_741_824.0
        if totalBytes > 0 {
            memoryPercent = min(100, max(0, Int((Double(usedBytes) / Double(totalBytes) * 100.0).rounded())))
        }
    }
}
