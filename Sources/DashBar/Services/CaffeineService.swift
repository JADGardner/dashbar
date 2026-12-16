import Foundation
import IOKit.pwr_mgt

/// Native macOS keep-awake ("Caffeine") controller backed by IOKit power assertions
/// (`kIOPMAssertionTypePreventUserIdleDisplaySleep`). Releases automatically on disable or app exit.
@MainActor
final class CaffeineService: ObservableObject {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var expiresAt: Date?
    @Published private(set) var remainingText: String?

    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion: Bool = false
    private var countdownTimer: Timer?

    func toggle() {
        if isActive {
            disable()
        } else {
            enable(duration: nil)
        }
    }

    func enable(duration: TimeInterval?) {
        releaseAssertion()

        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "DashBar Keep Awake" as CFString,
            &id
        )
        guard result == kIOReturnSuccess else { return }

        assertionID = id
        hasAssertion = true
        isActive = true

        countdownTimer?.invalidate()
        countdownTimer = nil

        if let duration, duration > 0 {
            expiresAt = Date().addingTimeInterval(duration)
            updateRemainingText()
            countdownTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tickCountdown() }
            }
        } else {
            expiresAt = nil
            remainingText = nil
        }
    }

    func disable() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        releaseAssertion()
        isActive = false
        expiresAt = nil
        remainingText = nil
    }

    private func tickCountdown() {
        guard isActive, let expiresAt else { return }
        if Date() >= expiresAt {
            disable()
        } else {
            updateRemainingText()
        }
    }

    private func updateRemainingText() {
        guard let expiresAt else {
            remainingText = nil
            return
        }
        let secs = max(0, Int(expiresAt.timeIntervalSinceNow.rounded(.up)))
        let mins = max(1, (secs + 59) / 60)
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            remainingText = m > 0 ? "\(h)h\(m)m" : "\(h)h"
        } else {
            remainingText = "\(mins)m"
        }
    }

    private func releaseAssertion() {
        if hasAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            hasAssertion = false
        }
    }
}
