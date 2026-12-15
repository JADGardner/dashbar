import SwiftUI

struct AppMenuDropdownView: View {
    let entries: [AXMenuEntry]
    var maxHeight: CGFloat = 580
    let onSelect: ([Int]) -> Void
    let onSizeChanged: () -> Void

    @State private var expandedSubmenuID: String?

    private var estimatedContentHeight: CGFloat {
        var total: CGFloat = 4
        for entry in entries {
            total += entry.kind == .separator ? 7 : 29
            if entry.kind == .submenu, expandedSubmenuID == entry.id {
                for child in entry.children {
                    total += child.kind == .separator ? 7 : 29
                }
            }
        }
        return min(maxHeight, max(36, total))
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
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
        .frame(width: 268, height: estimatedContentHeight)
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
