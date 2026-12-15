import SwiftUI

struct AppMenuDropdownView: View {
    let entries: [AXMenuEntry]
    let onSelect: ([Int]) -> Void
    let onSizeChanged: () -> Void

    @State private var expandedSubmenuID: String?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(entries) { entry in
                    switch entry.kind {
                    case .separator:
                        PopupDivider()

                    case .item:
                        PopupRowButton(
                            title: entry.title,
                            trailingText: entry.shortcut,
                            isEnabled: entry.isEnabled
                        ) {
                            onSelect(entry.path)
                        }

                    case .submenu:
                        let isExpanded = expandedSubmenuID == entry.id
                        PopupRowButton(
                            title: entry.title,
                            trailingSystemImage: isExpanded ? "chevron.down" : "chevron.right",
                            isEnabled: entry.isEnabled
                        ) {
                            expandedSubmenuID = isExpanded ? nil : entry.id
                            DispatchQueue.main.async { onSizeChanged() }
                        }

                        if isExpanded {
                            ForEach(entry.children) { child in
                                if child.kind == .separator {
                                    PopupDivider()
                                } else {
                                    PopupRowButton(
                                        title: child.title,
                                        trailingText: child.shortcut,
                                        isEnabled: child.isEnabled,
                                        indent: 14
                                    ) {
                                        onSelect(child.path)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: 268)
        }
        .frame(maxHeight: 620)
    }
}

/// Overflow menu (`»`) showing remaining menu titles that didn't fit on the bar.
struct OverflowMenusDropdownView: View {
    let titles: [AXMenuTitle]
    let onPickTitle: (AXMenuTitle) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(titles) { menu in
                PopupRowButton(title: menu.title, trailingSystemImage: "chevron.right") {
                    onPickTitle(menu)
                }
            }
        }
        .frame(width: 190)
    }
}
