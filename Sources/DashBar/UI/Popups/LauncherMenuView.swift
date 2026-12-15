import AppKit
import SwiftUI

struct LauncherMenuView: View {
    @ObservedObject var appSearch: AppSearchService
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

    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var showTrayApps = false
    @State private var expandedTrayApp: MenuBarAppItem?
    @State private var trayAppEntries: [AXMenuEntry] = []
    @FocusState private var searchFocused: Bool

    private var searchResults: [InstalledApp] {
        appSearch.search(query, limit: 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Instant fuzzy app search bar
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))

                TextField("Search apps…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .focused($searchFocused)
                    .onSubmit {
                        launchSelected()
                    }
                    .onChange(of: query) { _, _ in
                        selectedIndex = 0
                        DispatchQueue.main.async { onSizeChanged() }
                    }
                    .onKeyPress(.downArrow) {
                        let count = searchResults.count
                        if count > 0 { selectedIndex = (selectedIndex + 1) % count }
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        let count = searchResults.count
                        if count > 0 { selectedIndex = (selectedIndex - 1 + count) % count }
                        return .handled
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                        DispatchQueue.main.async { onSizeChanged() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(0.10))
            )
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 4)

            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                if searchResults.isEmpty {
                    Text("No matching apps")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                } else {
                    ForEach(Array(searchResults.enumerated()), id: \.element.id) { idx, app in
                        PopupRowButton(
                            title: app.name,
                            nsImage: app.icon,
                            trailingText: idx == selectedIndex ? "⏎" : nil,
                            isHighlighted: idx == selectedIndex
                        ) {
                            onClosePopup()
                            appSearch.launch(app)
                        }
                    }
                }
            } else {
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
        }
        .frame(width: 274)
        .onAppear {
            appSearch.refreshIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                searchFocused = true
            }
        }
    }

    private func launchSelected() {
        let list = searchResults
        guard !list.isEmpty else { return }
        let idx = min(max(0, selectedIndex), list.count - 1)
        let app = list[idx]
        onClosePopup()
        appSearch.launch(app)
    }
}
