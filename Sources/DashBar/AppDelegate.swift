import AppKit
import CPrivateBridge
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let configStore = ConfigStore()
    private let menuBarSuppressor = MenuBarSuppressor()
    private let popupManager = PopupManager()
    private let recordingMonitor = RecordingMonitor()
    private let privacyMonitor = PrivacyMonitor()
    private let caffeineService = CaffeineService()
    private let systemTrayService = SystemTrayService()
    private let appSearchService = AppSearchService()
    private let audioService = AudioService()
    private let batteryService = BatteryService()
    private let networkService = NetworkService()
    private let calendarService = CalendarService()

    private lazy var appTracker = AppTracker(configStore: configStore)
    private lazy var appMenuService = AppMenuService(appTracker: appTracker)
    private lazy var previewService = WindowPreviewService(configStore: configStore)
    private lazy var nowPlayingService = NowPlayingService(configStore: configStore)
    private lazy var systemStatsService = SystemStatsService(configStore: configStore)
    private lazy var bluetoothService = BluetoothService(configStore: configStore)
    private var screenManager: ScreenManager!
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard: avoid duplicate overlapping bars if launched twice
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != NSRunningApplication.current.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        // Accessory app: no Dock icon, never steals activation from regular apps
        NSApp.setActivationPolicy(.accessory)

        screenManager = ScreenManager(configStore: configStore) { [weak self] metrics, screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(
                BarView(
                    metrics: metrics,
                    screen: screen,
                    configStore: self.configStore,
                    appTracker: self.appTracker,
                    appSearch: self.appSearchService,
                    appMenuService: self.appMenuService,
                    previewService: self.previewService,
                    popupManager: self.popupManager,
                    recordingMonitor: self.recordingMonitor,
                    privacyMonitor: self.privacyMonitor,
                    caffeineService: self.caffeineService,
                    systemTrayService: self.systemTrayService,
                    nowPlayingService: self.nowPlayingService,
                    systemStatsService: self.systemStatsService,
                    bluetoothService: self.bluetoothService,
                    audioService: self.audioService,
                    batteryService: self.batteryService,
                    networkService: self.networkService,
                    calendarService: self.calendarService,
                    onOpenSettings: { [weak self] in self?.openSettingsWindow() },
                    onRevealNativeMenuBar: { [weak self] in self?.menuBarSuppressor.revealTemporarily(seconds: 8) },
                    onQuitDashBar: { NSApp.terminate(nil) }
                )
            )
        }

        // Close any open dropdown when ANOTHER app activates (ignore DashBar activating
        // itself when the Launcher grabs keyboard focus for search).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if activated?.bundleIdentifier == Bundle.main.bundleIdentifier {
                return
            }
            Task { @MainActor in
                self?.popupManager.close()
                self?.previewService.hide()
            }
        }

        // Close any open popup or preview if monitors are plugged/unplugged so nothing is orphaned
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.popupManager.close()
                self?.previewService.hide()
            }
        }

        menuBarSuppressor.setSuppressed(configStore.shouldSuppressNativeMenuBar)
        screenManager.syncScreens(forceReload: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        caffeineService.disable()
        menuBarSuppressor.restoreImmediately()
    }

    private func openSettingsWindow() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsView(
            configStore: configStore,
            screenManager: screenManager,
            calendarService: calendarService
        ) { [weak self] in
            guard let self else { return }
            self.menuBarSuppressor.setSuppressed(self.configStore.shouldSuppressNativeMenuBar)
            self.systemStatsService.sample()
            self.bluetoothService.refresh()
            self.screenManager.syncScreens(forceReload: true)
        }

        let controller = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: controller)
        window.title = "DashBar Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }
}
