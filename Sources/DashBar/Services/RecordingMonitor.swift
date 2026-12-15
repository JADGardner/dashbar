import Foundation

/// Watches for macOS screen recordings (`screencaptureui` menu bar extra) and surfaces
/// a bright red Stop button with elapsed duration on the bar so recordings are never hidden.
@MainActor
final class RecordingMonitor: ObservableObject {
    @Published private(set) var isRecording: Bool = false
    @Published private(set) var elapsedText: String = "0:00"

    private var timer: Timer?
    private var recordingPID: pid_t = 0
    private var recordingExtraIndex: Int = 0
    private var startedAt: Date?

    init() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func stopRecording() {
        guard isRecording, recordingPID > 0 else { return }
        AccessibilityBridge.pressMenuBarExtra(pid: recordingPID, index: recordingExtraIndex)
    }

    private func poll() {
        Task.detached(priority: .utility) {
            let pids = AccessibilityBridge.pids(named: "screencaptureui")
            var match: (pid_t, Int)?
            if let pid = pids.first {
                let extras = AccessibilityBridge.menuBarExtras(for: [pid])
                if let first = extras.first(where: { $0.width > 0 }) {
                    match = (first.pid, first.index)
                }
            }

            let foundMatch = match
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let (pid, idx) = foundMatch {
                    self.recordingPID = pid
                    self.recordingExtraIndex = idx
                    if self.startedAt == nil {
                        self.startedAt = Date()
                    }
                    let seconds = max(0, Int(Date().timeIntervalSince(self.startedAt ?? Date())))
                    if seconds >= 3600 {
                        self.elapsedText = String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
                    } else {
                        self.elapsedText = String(format: "%d:%02d", seconds / 60, seconds % 60)
                    }
                    self.isRecording = true
                } else if self.isRecording {
                    self.isRecording = false
                    self.startedAt = nil
                    self.recordingPID = 0
                    self.elapsedText = "0:00"
                }
            }
        }
    }
}
