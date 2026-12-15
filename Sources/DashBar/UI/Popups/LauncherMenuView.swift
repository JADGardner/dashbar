import AppKit
import SwiftUI

struct LauncherMenuView: View {
    let appleEntries: [AXMenuEntry]
    let menuBarApps: [MenuBarAppItem]
    let onPressAppleItem: ([Int]) -> Void
    let onOpenApplications: () -> Void
    let onOpenMenuBarApp: (MenuBarAppItem) -> Void
    let onClosePopup: () -> Void
    let onOpenSettings: () -> Void
    let onRevealNativeMenuBar: () -> Void
    let onQuitDashBar: () -> Void
    let onSizeChanged: () -> Void

    @State private var showTrayApps = false
    @State private var expandedTrayApp: MenuBarAppItem?
    @State private var trayAppEntries: [AXMenuEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            PopupRowButton(title: "Applications", systemImage: "square.grid.2x2") {
                onOpenApplications()
            }

            if !appleEntries.isEmpty {
                PopupDivider()
                ForEach(appleEntries) { entry in
                    switch entry.kind {
                    case .separator:
                        PopupDivider()
                    case .item, .submenu:
                        PopupRowButton(
                            title: entry.title,
                            trailingText: entry.shortcut,
                            isEnabled: entry.isEnabled
                        ) {
                            onPressAppleItem(entry.path)
                        }
                    }
                }
            }

            if !menuBarApps.isEmpty {
                PopupDivider()
                PopupRowButton(
                    title: "Menu Bar Apps (\(menuBarApps.count))",
                    systemImage: "menubar.rectangle",
                    trailingSystemImage: showTrayApps ? "chevron.down" : "chevron.right"
                ) {
                    showTrayApps.toggle()
                    if !showTrayApps {
                        expandedTrayApp = nil
                        trayAppEntries = []
                    }
                    DispatchQueue.main.async { onSizeChanged() }
                }

                if showTrayApps {
                    ForEach(menuBarApps) { item in
                        PopupRowButton(
                            title: item.name,
                            nsImage: item.icon,
                            trailingSystemImage: expandedTrayApp?.id == item.id ? "chevron.down" : "chevron.right",
                            indent: 10
                        ) {
                            if expandedTrayApp?.id == item.id {
                                expandedTrayApp = nil
                                trayAppEntries = []
                                DispatchQueue.main.async { onSizeChanged() }
                                return
                            }
                            let entries = AccessibilityBridge.menuBarExtraEntries(pid: item.pid, index: item.index)
                            if entries.isEmpty {
                                onOpenMenuBarApp(item)
                            } else {
                                expandedTrayApp = item
                                trayAppEntries = entries
                                DispatchQueue.main.async { onSizeChanged() }
                            }
                        }

                        if expandedTrayApp?.id == item.id {
                            ForEach(trayAppEntries) { entry in
                                if entry.kind == .separator {
                                    PopupDivider()
                                } else {
                                    PopupRowButton(
                                        title: entry.title,
                                        trailingText: entry.shortcut,
                                        isEnabled: entry.isEnabled,
                                        indent: 24
                                    ) {
                                        _ = AccessibilityBridge.pressMenuBarExtraItem(
                                            pid: item.pid,
                                            index: item.index,
                                            path: entry.path
                                        )
                                        onClosePopup()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            PopupDivider()
            PopupRowButton(title: "DashBar Settings…", systemImage: "slider.horizontal.3") {
                onOpenSettings()
            }
            PopupRowButton(title: "Reveal macOS Menu Bar (8s)", systemImage: "eye") {
                onRevealNativeMenuBar()
            }
            PopupRowButton(title: "Quit DashBar", systemImage: "power", isDestructive: true) {
                onQuitDashBar()
            }
        }
        .frame(width: 268)
    }
}
