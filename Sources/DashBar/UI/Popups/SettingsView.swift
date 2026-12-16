import AppKit
import CoreGraphics
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var screenManager: ScreenManager
    @ObservedObject var calendarService: CalendarService
    let onConfigChanged: () -> Void

    @State private var axTrusted = AccessibilityBridge.isTrusted
    @State private var screenRecordingAllowed = CGPreflightScreenCaptureAccess()
    @State private var launchAtLogin = (SMAppService.mainApp.status == .enabled)
    @State private var loginItemError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("DashBar Settings")
                    .font(.system(size: 18, weight: .bold))

                // General behavior & bar placement
                GroupBox("General") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Bar position")
                                .frame(width: 120, alignment: .leading)
                            Picker("", selection: Binding(
                                get: { configStore.config.barPosition },
                                set: {
                                    configStore.config.barPosition = $0
                                    configStore.save()
                                    onConfigChanged()
                                }
                            )) {
                                ForEach(BarPosition.allCases, id: \.self) { pos in
                                    Text(pos.displayName).tag(pos)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        if configStore.config.barPosition == .top {
                            Toggle("Hide native macOS menu bar behind DashBar", isOn: Binding(
                                get: { configStore.config.hideNativeMenuBar },
                                set: {
                                    configStore.config.hideNativeMenuBar = $0
                                    configStore.save()
                                    onConfigChanged()
                                }
                            ))
                        } else {
                            Text("Bottom mode leaves macOS's native top menu bar completely untouched.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Toggle("Auto-hide bar in full-screen apps", isOn: Binding(
                            get: { configStore.config.autoHideInFullscreen },
                            set: {
                                configStore.config.autoHideInFullscreen = $0
                                configStore.save()
                                onConfigChanged()
                            }
                        ))

                        Toggle("Launch DashBar at login", isOn: Binding(
                            get: { launchAtLogin },
                            set: { toggleLaunchAtLogin($0) }
                        ))
                        if let loginItemError {
                            Text(loginItemError)
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        }

                        HStack {
                            Text("Base bar height: \(Int(configStore.config.barHeight)) pt")
                                .frame(width: 170, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { configStore.config.barHeight },
                                    set: {
                                        configStore.config.barHeight = $0.rounded()
                                        configStore.save()
                                        onConfigChanged()
                                    }
                                ),
                                in: 26...44,
                                step: 1
                            )
                        }
                    }
                    .padding(6)
                }

                // Widgets & features
                GroupBox("Widgets & Features") {
                    VStack(alignment: .leading, spacing: 9) {
                        Toggle("Front application menus (File, Edit, View…)", isOn: Binding(
                            get: { configStore.config.showAppMenus },
                            set: {
                                configStore.config.showAppMenus = $0
                                configStore.save()
                                onConfigChanged()
                            }
                        ))

                        Toggle("Live window previews on app hover", isOn: Binding(
                            get: { configStore.config.showWindowPreviews },
                            set: {
                                configStore.config.showWindowPreviews = $0
                                configStore.save()
                            }
                        ))

                        Toggle("Now Playing media pill", isOn: Binding(
                            get: { configStore.config.showNowPlaying },
                            set: {
                                configStore.config.showNowPlaying = $0
                                configStore.save()
                                onConfigChanged()
                            }
                        ))

                        Toggle("Keep Awake (Caffeine) button", isOn: Binding(
                            get: { configStore.config.showCaffeine },
                            set: {
                                configStore.config.showCaffeine = $0
                                configStore.save()
                                onConfigChanged()
                            }
                        ))

                        Toggle("Compact CPU & RAM readout", isOn: Binding(
                            get: { configStore.config.showSystemStats },
                            set: {
                                configStore.config.showSystemStats = $0
                                configStore.save()
                                onConfigChanged()
                            }
                        ))

                        Toggle("Bluetooth / AirPods battery indicator", isOn: Binding(
                            get: { configStore.config.showBluetoothBattery },
                            set: {
                                configStore.config.showBluetoothBattery = $0
                                configStore.save()
                                onConfigChanged()
                            }
                        ))
                    }
                    .padding(6)
                }

                // Per-display scaling
                GroupBox("Per-Display Scale") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(screenManager.displays, id: \.uuid) { display in
                            let scale = configStore.scale(forDisplayUUID: display.uuid)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(display.localizedName)
                                        .font(.system(size: 13, weight: .medium))
                                    Text("\(Int(display.frame.width))×\(Int(display.frame.height)) · \(display.hasNotch ? "Notched" : "No notch")")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Slider(
                                    value: Binding(
                                        get: { scale },
                                        set: {
                                            configStore.setScale($0, forDisplayUUID: display.uuid)
                                            onConfigChanged()
                                        }
                                    ),
                                    in: 0.9...1.5,
                                    step: 0.05
                                )
                                .frame(width: 140)
                                Text("\(Int((scale * 100).rounded()))%")
                                    .font(.system(size: 12).monospacedDigit())
                                    .frame(width: 42, alignment: .trailing)
                            }
                        }
                    }
                    .padding(6)
                }

                // Permissions
                GroupBox("Permissions") {
                    VStack(alignment: .leading, spacing: 10) {
                        PermissionRow(
                            title: "Accessibility",
                            detail: "App menus, tray icons, Dock badges, screen recording stop button",
                            granted: axTrusted
                        ) {
                            AccessibilityBridge.promptForAccess()
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }

                        PermissionRow(
                            title: "Screen Recording",
                            detail: "Live window thumbnail previews on hover",
                            granted: screenRecordingAllowed
                        ) {
                            _ = CGRequestScreenCaptureAccess()
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }

                        PermissionRow(
                            title: "Calendar",
                            detail: "Today's upcoming events in the clock dropdown",
                            granted: calendarService.hasAccess
                        ) {
                            calendarService.requestAccess()
                        }

                        HStack {
                            Spacer()
                            Button("Refresh Status") {
                                axTrusted = AccessibilityBridge.isTrusted
                                screenRecordingAllowed = CGPreflightScreenCaptureAccess()
                                launchAtLogin = (SMAppService.mainApp.status == .enabled)
                                calendarService.refresh()
                            }
                        }
                    }
                    .padding(6)
                }

                // Config file shortcut
                HStack {
                    Text(configStore.configURL.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Reveal config.json") {
                        NSWorkspace.shared.activateFileViewerSelecting([configStore.configURL])
                    }
                }
            }
            .padding(20)
        }
        .frame(width: 500, height: 620)
    }

    private func toggleLaunchAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            loginItemError = "Could not update Login Item: \(error.localizedDescription)"
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let onGrant: () -> Void

    var body: some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Grant…", action: onGrant)
            } else {
                Text("Granted")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
