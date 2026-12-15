import AppKit
import CoreAudio
import CoreMediaIO
import Foundation

/// Watches microphone (per-process CoreAudio input) and camera (CoreMediaIO) usage
/// so the privacy dot works just like macOS's native indicator even when the menu bar is hidden.
@MainActor
final class PrivacyMonitor: ObservableObject {
    @Published private(set) var micInUse: Bool = false
    @Published private(set) var cameraInUse: Bool = false
    @Published private(set) var micApps: [String] = []

    var isVisible: Bool { micInUse || cameraInUse }

    private var timer: Timer?

    init() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    private func poll() {
        Task.detached(priority: .utility) {
            let apps = Self.activeMicrophoneApps()
            let cam = Self.isCameraRunning()
            await MainActor.run { [weak self] in
                guard let self else { return }
                let mic = !apps.isEmpty
                if self.micInUse != mic { self.micInUse = mic }
                if self.cameraInUse != cam { self.cameraInUse = cam }
                if self.micApps != apps { self.micApps = apps }
            }
        }
    }

    nonisolated private static func activeMicrophoneApps() -> [String] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var procs = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &procs) == noErr else {
            return []
        }

        var seen: Set<String> = []
        var names: [String] = []

        for proc in procs {
            var runningAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var isRunning: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(proc, &runningAddr, 0, nil, &runSize, &isRunning) == noErr,
                  isRunning != 0 else {
                continue
            }

            var pidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            _ = AudioObjectGetPropertyData(proc, &pidAddr, 0, nil, &pidSize, &pid)

            var label = NSRunningApplication(processIdentifier: pid)?.localizedName
            if label == nil {
                var bidAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyBundleID,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                var cfBid: Unmanaged<CFString>?
                var bidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
                if AudioObjectGetPropertyData(proc, &bidAddr, 0, nil, &bidSize, &cfBid) == noErr,
                   let str = cfBid?.takeRetainedValue() as String?, !str.isEmpty {
                    label = str
                }
            }
            let finalName = (label?.isEmpty == false ? label! : "PID \(pid)")
            if seen.insert(finalName).inserted {
                names.append(finalName)
            }
        }
        return names
    }

    nonisolated private static func isCameraRunning() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else {
            return false
        }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &devices) == noErr else {
            return false
        }

        let actualCount = Int(used) / MemoryLayout<CMIOObjectID>.size
        for i in 0..<actualCount {
            var runAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
            )
            var running: UInt32 = 0
            var got: UInt32 = 0
            if CMIOObjectGetPropertyData(devices[i], &runAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }
}
