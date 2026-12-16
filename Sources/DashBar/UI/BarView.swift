import AppKit
import Combine
import SwiftUI

private struct LeftStripWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct RightStripWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct BarView: View {
    let metrics: DisplayMetrics
    let screen: NSScreen

    @ObservedObject var configStore: ConfigStore
    @ObservedObject var appTracker: AppTracker
    @ObservedObject var appSearch: AppSearchService
    @ObservedObject var appMenuService: AppMenuService
    @ObservedObject var previewService: WindowPreviewService
    @ObservedObject var popupManager: PopupManager
    @ObservedObject var recordingMonitor: RecordingMonitor
    @ObservedObject var privacyMonitor: PrivacyMonitor
    @ObservedObject var caffeineService: CaffeineService
    @ObservedObject var systemTrayService: SystemTrayService
    @ObservedObject var nowPlayingService: NowPlayingService
    @ObservedObject var systemStatsService: SystemStatsService
    @ObservedObject var bluetoothService: BluetoothService
    @ObservedObject var audioService: AudioService
    @ObservedObject var batteryService: BatteryService
    @ObservedObject var networkService: NetworkService
    @ObservedObject var calendarService: CalendarService

    let onOpenSettings: () -> Void
    let onRevealNativeMenuBar: () -> Void
    let onQuitDashBar: () -> Void

    @State private var leftStripWidth: CGFloat = 240
    @State private var rightStripWidth: CGFloat = 280
    @State private var clockText: String = BarView.formattedClock()
    @State private var launcherIcon: NSImage? = nil

    private let clockTimer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    private var s: CGFloat { metrics.scale }
    private var barH: CGFloat { metrics.barHeight }
    private var itemH: CGFloat { max(20, barH - 6) }
    private var iconSize: CGFloat { max(16, (barH * 0.62).rounded()) }
    private var fontSize: CGFloat { (13.0 * min(s, 1.25)).rounded() }

    var body: some View {
        let leftBudget = max(0, metrics.notchLeft - leftStripWidth - 14)
        let rightBudget = max(0, (metrics.frame.width - rightStripWidth) - metrics.notchRight - 14)
        let split = configStore.config.showAppMenus
            ? appMenuService.splitMenus(
                leftBudget: leftBudget,
                rightBudget: rightBudget,
                fontSize: fontSize,
                itemHorizontalPadding: 14,
                itemSpacing: 2,
                moreButtonWidth: 30
            )
            : MenuLayoutSplit(left: [], right: [], overflow: [])

        ZStack(alignment: .leading) {
            // Frosted dark glass bar backdrop
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            Color(nsColor: NSColor(red: 0.06, green: 0.06, blue: 0.09, alpha: 0.32))

            // 1. Left zone: Launcher + Pinned & Running Apps
            HStack(spacing: 2) {
                LauncherButton(
                    icon: launcherIcon,
                    iconSize: iconSize,
                    itemHeight: itemH,
                    isActive: popupManager.activePopupID == "launcher-\(metrics.displayID)",
                    onLeftClick: { rect in openLauncherMenu(at: rect) },
                    onRightClick: { _ in openApplicationsLauncher() }
                )

                ForEach(appTracker.apps) { app in
                    TaskbarAppButton(
                        app: app,
                        iconSize: iconSize,
                        barHeight: barH,
                        itemHeight: itemH,
                        isContextMenuOpen: popupManager.activePopupID == "ctx-\(app.bundleID)",
                        onLeftClick: { _ in
                            previewService.hide()
                            popupManager.close()
                            appTracker.handleLeftClick(on: app)
                        },
                        onRightClick: { rect in
                            previewService.hide()
                            openAppContextMenu(for: app, at: rect)
                        },
                        onMiddleClick: { _ in
                            previewService.hide()
                            popupManager.close()
                            appTracker.handleMiddleClick(on: app)
                        },
                        onScroll: { delta in
                            previewService.hide()
                            appTracker.handleScroll(on: app, delta: delta)
                        },
                        onHoverChanged: { hovered, rect in
                            if hovered {
                                guard popupManager.activePopupID == nil else { return }
                                previewService.iconEntered(app: app, iconScreenRect: rect, screen: screen)
                            } else {
                                previewService.iconExited(bundleID: app.bundleID)
                            }
                        },
                        onDropApp: { sourceBundleID in
                            appTracker.moveApp(sourceBundleID, toSlotOf: app.bundleID)
                        },
                        onFileDragHover: {
                            appTracker.raiseForDragHover(app)
                        },
                        onDropFiles: { urls in
                            appTracker.openFiles(urls, with: app)
                        }
                    )
                }
            }
            .padding(.leading, 8)
            .background(GeometryReader { g in
                Color.clear.preference(key: LeftStripWidthKey.self, value: g.size.width + 8)
            })

            // 2. Center-left menus (strictly bounded between leftStripWidth and notchLeft — ZERO overlap!)
            if !split.left.isEmpty, leftBudget > 20 {
                HStack(spacing: 2) {
                    Spacer(minLength: 0)
                    ForEach(split.left) { menu in
                        MenuTitleButton(
                            title: menu.title,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "menu-\(menu.id)",
                            onClick: { rect in openAppMenu(menu, at: rect) }
                        )
                    }
                }
                .frame(width: leftBudget, height: barH, alignment: .trailing)
                .clipped()
                .offset(x: leftStripWidth + 8)
            }

            // 3. Center-right menus + overflow (strictly bounded between notchRight and rightStrip — ZERO overlap!)
            if (!split.right.isEmpty || !split.overflow.isEmpty), rightBudget > 20 {
                HStack(spacing: 2) {
                    ForEach(split.right) { menu in
                        MenuTitleButton(
                            title: menu.title,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "menu-\(menu.id)",
                            onClick: { rect in openAppMenu(menu, at: rect) }
                        )
                    }
                    if !split.overflow.isEmpty {
                        MenuTitleButton(
                            title: "»",
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "menu-more",
                            onClick: { rect in openOverflowMenus(split.overflow, at: rect) }
                        )
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: rightBudget, height: barH, alignment: .leading)
                .clipped()
                .offset(x: metrics.notchRight + 4)
            }

            // 4. Right zone: Now Playing, System Stats, Bluetooth, Recording Stop, Privacy, System Icons, Battery, Wi-Fi, Volume, Control Center, Clock
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    if configStore.config.showNowPlaying, let media = nowPlayingService.current {
                        NowPlayingBarPill(
                            info: media,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "nowplaying",
                            onClick: { rect in openNowPlayingPopup(at: rect) },
                            onMiddleClick: { _ in nowPlayingService.togglePlayPause() }
                        )
                    }

                    if configStore.config.showSystemStats {
                        SystemStatsBarButton(
                            stats: systemStatsService,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "sysstats",
                            onClick: { rect in openSystemStatsPopup(at: rect) }
                        )
                    }

                    if configStore.config.showBluetoothBattery, let bt = bluetoothService.featuredDevice {
                        BluetoothBarButton(
                            device: bt,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "bluetooth",
                            onClick: { rect in openBluetoothPopup(at: rect) }
                        )
                    }

                    if recordingMonitor.isRecording {
                        RecordingStopPill(
                            elapsed: recordingMonitor.elapsedText,
                            itemHeight: max(18, itemH - 3),
                            onStop: { recordingMonitor.stopRecording() }
                        )
                    }

                    if privacyMonitor.isVisible {
                        PrivacyDotButton(
                            cameraOn: privacyMonitor.cameraInUse,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "privacy",
                            onClick: { rect in openPrivacyPopup(at: rect) }
                        )
                    }

                    ForEach(systemTrayService.transientSystemIcons) { sysItem in
                        StatusIconButton(
                            symbol: sysItem.symbolName,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: false,
                            tooltip: sysItem.description,
                            onClick: { _ in
                                popupManager.close()
                                systemTrayService.clickSystemIcon(sysItem)
                            }
                        )
                    }

                    if configStore.config.showCaffeine {
                        CaffeineBarButton(
                            caffeine: caffeineService,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "caffeine",
                            onLeftClick: { _ in
                                popupManager.close()
                                caffeineService.toggle()
                            },
                            onRightClick: { rect in
                                openCaffeinePopup(at: rect)
                            }
                        )
                    }

                    if batteryService.hasBattery {
                        BatteryBarButton(
                            battery: batteryService,
                            fontSize: fontSize,
                            itemHeight: itemH,
                            isActive: popupManager.activePopupID == "battery",
                            onClick: { rect in openBatteryPopup(at: rect) }
                        )
                    }

                    StatusIconButton(
                        symbol: networkService.symbolName,
                        fontSize: fontSize,
                        itemHeight: itemH,
                        isActive: popupManager.activePopupID == "wifi",
                        tooltip: "Wi-Fi",
                        onClick: { rect in openWifiPopup(at: rect) }
                    )

                    StatusIconButton(
                        symbol: audioService.symbolName,
                        fontSize: fontSize,
                        itemHeight: itemH,
                        isActive: popupManager.activePopupID == "sound",
                        tooltip: "Volume",
                        onClick: { rect in openSoundPopup(at: rect) },
                        onScroll: { delta in
                            audioService.setVolume(audioService.volume + Double(delta) * 0.15)
                        }
                    )

                    StatusIconButton(
                        symbol: "switch.2",
                        fontSize: fontSize,
                        itemHeight: itemH,
                        isActive: popupManager.activePopupID == "controlcenter-perm",
                        tooltip: "Control Center",
                        onClick: { rect in
                            if AccessibilityBridge.isTrusted {
                                popupManager.close()
                                systemTrayService.openControlCenter()
                            } else {
                                popupManager.toggle(
                                    id: "controlcenter-perm",
                                    anchorScreenRect: rect,
                                    screen: screen,
                                    alignment: .trailing
                                ) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        PopupRowButton(
                                            title: "Allow Accessibility for Control Center…",
                                            systemImage: "exclamationmark.triangle.fill"
                                        ) {
                                            popupManager.close()
                                            AccessibilityBridge.promptForAccess()
                                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                                NSWorkspace.shared.open(url)
                                            }
                                        }
                                    }
                                    .frame(width: 280)
                                }
                            }
                        }
                    )

                    ClockBarButton(
                        text: clockText,
                        fontSize: fontSize,
                        itemHeight: itemH,
                        isActive: popupManager.activePopupID == "clock",
                        onClick: { rect in openClockPopup(at: rect) }
                    )
                }
                .padding(.trailing, metrics.barPosition == .top ? 24 : 10)
                .background(GeometryReader { g in
                    Color.clear.preference(key: RightStripWidthKey.self, value: g.size.width + (metrics.barPosition == .top ? 24 : 10))
                })
            }
        }
        .frame(width: metrics.frame.width, height: barH)
        .onPreferenceChange(LeftStripWidthKey.self) { w in
            if abs(w - leftStripWidth) > 0.5 { leftStripWidth = w }
        }
        .onPreferenceChange(RightStripWidthKey.self) { w in
            if abs(w - rightStripWidth) > 0.5 { rightStripWidth = w }
        }
        .onReceive(clockTimer) { _ in
            clockText = Self.formattedClock()
        }
        .onAppear {
            loadLauncherIcon()
        }
        .onChange(of: configStore.config.launcherIconPath) { _, _ in
            loadLauncherIcon()
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Popup openers

    private func openLauncherMenu(at rect: NSRect) {
        previewService.hide()
        let pid = appMenuService.frontAppPID > 0 ? appMenuService.frontAppPID : NSRunningApplication.current.processIdentifier
        let appleEntries = AccessibilityBridge.menuEntries(for: pid, menuIndex: 0)
        systemTrayService.refreshNow()

        popupManager.toggle(
            id: "launcher-\(metrics.displayID)",
            anchorScreenRect: rect,
            screen: screen,
            alignment: .leading,
            wantsKeyboardFocus: true
        ) {
            LauncherMenuView(
                appSearch: appSearch,
                appleEntries: appleEntries,
                menuBarApps: systemTrayService.menuBarApps,
                onPressAppleItem: { path in
                    popupManager.close()
                    _ = AccessibilityBridge.pressMenuItem(for: pid, menuIndex: 0, path: path)
                },
                onOpenApplications: {
                    popupManager.close()
                    openApplicationsLauncher()
                },
                onOpenMenuBarApp: { item in
                    popupManager.close()
                    AccessibilityBridge.pressMenuBarExtra(pid: item.pid, index: item.index)
                },
                onClosePopup: {
                    popupManager.close()
                },
                onOpenSettings: {
                    popupManager.close()
                    onOpenSettings()
                },
                onRevealNativeMenuBar: {
                    popupManager.close()
                    onRevealNativeMenuBar()
                },
                onQuitDashBar: {
                    popupManager.close()
                    onQuitDashBar()
                },
                onSizeChanged: {
                    popupManager.updateSize()
                }
            )
        }
    }

    private func openApplicationsLauncher() {
        let appsURL = URL(fileURLWithPath: "/System/Applications/Apps.app")
        let launchpadURL = URL(fileURLWithPath: "/System/Applications/Launchpad.app")
        if FileManager.default.fileExists(atPath: appsURL.path) {
            NSWorkspace.shared.open(appsURL)
        } else if FileManager.default.fileExists(atPath: launchpadURL.path) {
            NSWorkspace.shared.open(launchpadURL)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
        }
    }

    private func openAppContextMenu(for app: TaskbarApp, at rect: NSRect) {
        popupManager.toggle(
            id: "ctx-\(app.bundleID)",
            anchorScreenRect: rect,
            screen: screen,
            alignment: .leading
        ) {
            AppContextMenuView(
                app: app,
                onTogglePin: {
                    popupManager.close()
                    appTracker.togglePin(app)
                },
                onOpenSettings: {
                    popupManager.close()
                    appTracker.openSettings(for: app)
                },
                onHide: {
                    popupManager.close()
                    appTracker.hide(app)
                },
                onQuit: {
                    popupManager.close()
                    appTracker.quit(app)
                }
            )
        }
    }

    private func openAppMenu(_ menu: AXMenuTitle, at rect: NSRect) {
        previewService.hide()
        let pid = appMenuService.frontAppPID
        let entries = appMenuService.fetchEntries(menuIndex: menu.id, pid: pid)
        guard !entries.isEmpty else { return }

        let maxMenuHeight = max(220, screen.frame.height - metrics.barHeight - 40)
        popupManager.toggle(
            id: "menu-\(menu.id)",
            anchorScreenRect: rect,
            screen: screen,
            alignment: .center
        ) {
            AppMenuDropdownView(
                entries: entries,
                maxHeight: maxMenuHeight,
                onSelect: { path in
                    popupManager.close()
                    appMenuService.pressItem(menuIndex: menu.id, path: path, pid: pid)
                },
                onSizeChanged: {
                    popupManager.updateSize()
                }
            )
        }
    }

    private func openOverflowMenus(_ titles: [AXMenuTitle], at rect: NSRect) {
        previewService.hide()
        popupManager.toggle(
            id: "menu-more",
            anchorScreenRect: rect,
            screen: screen,
            alignment: .center
        ) {
            OverflowMenusDropdownView(titles: titles) { picked in
                openAppMenu(picked, at: rect)
            }
        }
    }

    private func openNowPlayingPopup(at rect: NSRect) {
        previewService.hide()
        popupManager.toggle(id: "nowplaying", anchorScreenRect: rect, screen: screen, alignment: .center) {
            NowPlayingPopupView(nowPlaying: nowPlayingService)
        }
    }

    private func openSystemStatsPopup(at rect: NSRect) {
        previewService.hide()
        systemStatsService.sample()
        popupManager.toggle(id: "sysstats", anchorScreenRect: rect, screen: screen, alignment: .center) {
            SystemStatsPopupView(stats: systemStatsService) { popupManager.close() }
        }
    }

    private func openBluetoothPopup(at rect: NSRect) {
        previewService.hide()
        bluetoothService.refresh()
        popupManager.toggle(id: "bluetooth", anchorScreenRect: rect, screen: screen, alignment: .center) {
            BluetoothPopupView(bluetooth: bluetoothService) { popupManager.close() }
        }
    }

    private func openCaffeinePopup(at rect: NSRect) {
        previewService.hide()
        popupManager.toggle(id: "caffeine", anchorScreenRect: rect, screen: screen, alignment: .center) {
            CaffeinePopupView(caffeine: caffeineService) { popupManager.close() }
        }
    }

    private func openPrivacyPopup(at rect: NSRect) {
        previewService.hide()
        popupManager.toggle(id: "privacy", anchorScreenRect: rect, screen: screen, alignment: .center) {
            PrivacyPopupView(privacy: privacyMonitor)
        }
    }

    private func openBatteryPopup(at rect: NSRect) {
        previewService.hide()
        batteryService.refresh()
        popupManager.toggle(id: "battery", anchorScreenRect: rect, screen: screen, alignment: .center) {
            BatteryPopupView(battery: batteryService) { popupManager.close() }
        }
    }

    private func openWifiPopup(at rect: NSRect) {
        previewService.hide()
        networkService.refresh()
        popupManager.toggle(id: "wifi", anchorScreenRect: rect, screen: screen, alignment: .center) {
            WifiPopupView(network: networkService) { popupManager.close() }
        }
    }

    private func openSoundPopup(at rect: NSRect) {
        previewService.hide()
        audioService.refresh()
        popupManager.toggle(id: "sound", anchorScreenRect: rect, screen: screen, alignment: .center) {
            SoundPopupView(audio: audioService) { popupManager.close() }
        }
    }

    private func openClockPopup(at rect: NSRect) {
        previewService.hide()
        calendarService.refresh()
        popupManager.toggle(id: "clock", anchorScreenRect: rect, screen: screen, alignment: .trailing) {
            ClockPopupView(
                calendarService: calendarService,
                worldClocks: configStore.config.worldClocks,
                onOpenNotifications: { systemTrayService.openNotificationCenter() },
                onClose: { popupManager.close() }
            )
        }
    }

    private func loadLauncherIcon() {
        if let path = configStore.config.launcherIconPath,
           FileManager.default.fileExists(atPath: path),
           let img = NSImage(contentsOfFile: path) {
            launcherIcon = img
        } else {
            launcherIcon = nil
        }
    }

    private static func formattedClock() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEE d MMM  HH:mm"
        return fmt.string(from: Date())
    }
}

// MARK: - Bar item subviews

private struct LauncherButton: View {
    let icon: NSImage?
    let iconSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onLeftClick: (NSRect) -> Void
    let onRightClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))

            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: iconSize, height: iconSize)
            } else {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: iconSize * 0.72, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .frame(width: itemHeight + 6, height: itemHeight)
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onLeftClick,
                onRightClick: onRightClick,
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
    }
}

private struct TaskbarAppButton: View {
    let app: TaskbarApp
    let iconSize: CGFloat
    let barHeight: CGFloat
    let itemHeight: CGFloat
    let isContextMenuOpen: Bool
    let onLeftClick: (NSRect) -> Void
    let onRightClick: (NSRect) -> Void
    let onMiddleClick: (NSRect) -> Void
    let onScroll: (CGFloat) -> Void
    let onHoverChanged: (Bool, NSRect) -> Void
    let onDropApp: (String) -> Void
    let onFileDragHover: () -> Void
    let onDropFiles: ([URL]) -> Void

    @State private var isHovered = false
    @State private var isDragTarget = false

    private let accent = Color(red: 0.48, green: 0.64, blue: 0.97)

    var body: some View {
        ZStack {
            // Soft hover / drop highlight pill
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    isDragTarget ? accent.opacity(0.32) :
                    isContextMenuOpen ? Color.white.opacity(0.24) :
                    (isHovered ? Color.white.opacity(0.16) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isDragTarget ? accent.opacity(0.85) : Color.clear, lineWidth: 1.5)
                )
                .frame(width: itemHeight + 8, height: itemHeight)

            // App icon
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
                .opacity(app.isHidden ? 0.55 : 1.0)
                .offset(y: isHovered ? -1 : 0)
                .animation(.easeOut(duration: 0.12), value: isHovered)

            // Notification badge overlaid cleanly inside the SAME view (never steals hover!)
            if let badge = app.badge {
                Text(badge)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 13, minHeight: 13)
                    .background(Color(red: 0.90, green: 0.28, blue: 0.30), in: Capsule())
                    .offset(x: iconSize * 0.42, y: -iconSize * 0.36)
            }

            // Running / Focused underline (segmented when 2+ windows are open)
            if app.isRunning {
                let segments = min(4, max(1, app.windowCount))
                let color = app.isFrontmost ? accent : Color.white.opacity(0.62)
                let height: CGFloat = app.isFrontmost ? 2.5 : 2.0
                VStack {
                    Spacer(minLength: 0)
                    if segments == 1 {
                        Capsule()
                            .fill(color)
                            .frame(width: app.isFrontmost ? 16 : 8, height: height)
                            .padding(.bottom, 1)
                    } else {
                        HStack(spacing: 2) {
                            ForEach(0..<segments, id: \.self) { _ in
                                Capsule()
                                    .fill(color)
                                    .frame(width: segments == 2 ? 7 : (segments == 3 ? 5 : 4), height: height)
                            }
                        }
                        .padding(.bottom, 1)
                    }
                }
            }
        }
        .frame(width: itemHeight + 8, height: barHeight)
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onLeftClick,
                onRightClick: onRightClick,
                onMiddleClick: onMiddleClick,
                onHoverChanged: { hovered, rect in
                    isHovered = hovered
                    onHoverChanged(hovered, rect)
                },
                onScroll: onScroll,
                dragAppBundleID: app.bundleID,
                dragAppIcon: app.icon,
                onDropApp: onDropApp,
                onDragTargetChanged: { isDragTarget = $0 },
                onFileDragHover: onFileDragHover,
                onDropFiles: onDropFiles
            )
        )
    }
}

private struct NowPlayingBarPill: View {
    let info: NowPlayingInfo
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void
    let onMiddleClick: (NSRect) -> Void

    @State private var isHovered = false

    private var summary: String {
        if info.artist.isEmpty { return info.title }
        return "\(info.title) — \(info.artist)"
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "music.note")
                .font(.system(size: fontSize * 0.85, weight: .semibold))
                .foregroundStyle(Color(red: 0.48, green: 0.64, blue: 0.97))
            Text(summary)
                .font(.system(size: fontSize * 0.88, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 150, alignment: .leading)
        }
        .padding(.horizontal, 7)
        .frame(height: itemHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.white.opacity(0.07)))
        )
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onClick,
                onMiddleClick: onMiddleClick,
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
    }
}

private struct SystemStatsBarButton: View {
    @ObservedObject var stats: SystemStatsService
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "cpu")
                .font(.system(size: fontSize * 0.82, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
            Text(String(format: "%d%% · %.0fG", stats.cpuPercent, stats.usedMemoryGB))
                .font(.system(size: fontSize * 0.86, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.horizontal, 6)
        .frame(height: itemHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
        )
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onClick,
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
    }
}

private struct BluetoothBarButton: View {
    let device: BluetoothDeviceInfo
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: device.isAudioDevice ? "airpodspro" : "dot.radiowaves.left.and.right")
                .font(.system(size: fontSize * 0.85, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
            if let pct = device.primaryPercent {
                Text("\(pct)%")
                    .font(.system(size: fontSize * 0.86, weight: .semibold).monospacedDigit())
                    .foregroundStyle(pct <= 20 ? Color.orange : Color.white.opacity(0.9))
            }
        }
        .padding(.horizontal, 6)
        .frame(height: itemHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
        )
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onClick,
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
        .help(device.name)
    }
}

private struct MenuTitleButton: View {
    let title: String
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        Text(title)
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .frame(height: itemHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
            )
            .overlay(
                BarInteractionOverlay(
                    onLeftClick: onClick,
                    onHoverChanged: { hovered, _ in isHovered = hovered }
                )
            )
    }
}

private struct RecordingStopPill: View {
    let elapsed: String
    let itemHeight: CGFloat
    let onStop: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(.white)
                .frame(width: 8, height: 8)
            Text(elapsed)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 8)
        .frame(height: itemHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? Color(red: 1.0, green: 0.27, blue: 0.23) : Color(red: 1.0, green: 0.23, blue: 0.19, opacity: 0.85))
        )
        .overlay(
            BarInteractionOverlay(
                onLeftClick: { _ in onStop() },
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
        .help("Stop Screen Recording (⌃⌘Esc)")
    }
}

private struct CaffeineBarButton: View {
    @ObservedObject var caffeine: CaffeineService
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onLeftClick: (NSRect) -> Void
    let onRightClick: (NSRect) -> Void

    @State private var isHovered = false

    private let activeColor = Color(red: 1.0, green: 0.72, blue: 0.28)

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: caffeine.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: fontSize * 0.92, weight: .semibold))
                .foregroundStyle(caffeine.isActive ? activeColor : Color.white.opacity(0.68))

            if caffeine.isActive, let remaining = caffeine.remainingText {
                Text(remaining)
                    .font(.system(size: fontSize * 0.84, weight: .semibold).monospacedDigit())
                    .foregroundStyle(activeColor)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: itemHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
        )
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onLeftClick,
                onRightClick: onRightClick,
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
        .help(caffeine.isActive ? "Keep Awake: On (left-click to disable, right-click for timer)" : "Keep Awake: Off (left-click to enable, right-click for timer)")
    }
}

private struct PrivacyDotButton: View {
    let cameraOn: Bool
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        Circle()
            .fill(cameraOn ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color(red: 1.0, green: 0.62, blue: 0.04))
            .frame(width: 8, height: 8)
            .padding(.horizontal, 7)
            .frame(height: itemHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
            )
            .overlay(
                BarInteractionOverlay(
                    onLeftClick: onClick,
                    onHoverChanged: { hovered, _ in isHovered = hovered }
                )
            )
    }
}

private struct StatusIconButton: View {
    let symbol: String
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let tooltip: String
    let onClick: (NSRect) -> Void
    var onScroll: ((CGFloat) -> Void)? = nil

    @State private var isHovered = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: fontSize * 0.95, weight: .semibold))
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 6)
            .frame(height: itemHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
            )
            .overlay(
                BarInteractionOverlay(
                    onLeftClick: onClick,
                    onHoverChanged: { hovered, _ in isHovered = hovered },
                    onScroll: onScroll
                )
            )
            .help(tooltip)
    }
}

private struct BatteryBarButton: View {
    @ObservedObject var battery: BatteryService
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: battery.symbolName)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(battery.isCharging ? Color.green : (battery.percentage <= 15 ? Color.red : Color.white.opacity(0.92)))
            Text("\(battery.percentage)%")
                .font(.system(size: fontSize * 0.92, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 6)
        .frame(height: itemHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
        )
        .overlay(
            BarInteractionOverlay(
                onLeftClick: onClick,
                onHoverChanged: { hovered, _ in isHovered = hovered }
            )
        )
    }
}

private struct ClockBarButton: View {
    let text: String
    let fontSize: CGFloat
    let itemHeight: CGFloat
    let isActive: Bool
    let onClick: (NSRect) -> Void

    @State private var isHovered = false

    var body: some View {
        Text(text)
            .font(.system(size: fontSize * 0.96, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.94))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: itemHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.16) : Color.clear))
            )
            .overlay(
                BarInteractionOverlay(
                    onLeftClick: onClick,
                    onHoverChanged: { hovered, _ in isHovered = hovered }
                )
            )
    }
}
