import AppKit
import Combine
import Foundation

struct MenuLayoutSplit: Equatable {
    let left: [AXMenuTitle]
    let right: [AXMenuTitle]
    let overflow: [AXMenuTitle]
}

@MainActor
final class AppMenuService: ObservableObject {
    @Published private(set) var frontAppPID: pid_t = 0
    @Published private(set) var frontAppName: String = ""
    /// Menus starting at index 2 (File, Edit, View, ...); index 0 is Apple, 1 is App menu.
    @Published private(set) var visibleMenus: [AXMenuTitle] = []

    private var cancellables: Set<AnyCancellable> = []
    private var refreshTask: Task<Void, Never>?

    init(appTracker: AppTracker) {
        appTracker.$frontmostApp
            .sink { [weak self] app in
                self?.refresh(for: app)
            }
            .store(in: &cancellables)
    }

    func refresh(for app: NSRunningApplication?) {
        let pid = app?.processIdentifier ?? 0
        let name = app?.localizedName ?? ""
        frontAppPID = pid
        frontAppName = name

        refreshTask?.cancel()
        guard pid > 0 else {
            visibleMenus = []
            return
        }

        refreshTask = Task.detached(priority: .userInitiated) {
            let titles = AccessibilityBridge.menuTitles(for: pid)
            let filtered = titles.filter { $0.id >= 2 && !$0.title.isEmpty }
            await MainActor.run { [weak self] in
                guard let self, self.frontAppPID == pid else { return }
                if self.visibleMenus != filtered {
                    self.visibleMenus = filtered
                }
            }
        }
    }

    /// Computes an overlap-free split of `visibleMenus` around the notch for a specific screen's exact budgets.
    func splitMenus(
        leftBudget: CGFloat,
        rightBudget: CGFloat,
        fontSize: CGFloat,
        itemHorizontalPadding: CGFloat = 14,
        itemSpacing: CGFloat = 2,
        moreButtonWidth: CGFloat = 30
    ) -> MenuLayoutSplit {
        let menus = visibleMenus
        guard !menus.isEmpty else { return MenuLayoutSplit(left: [], right: [], overflow: []) }

        let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let widths: [CGFloat] = menus.map { menu in
            let w = ceil((menu.title as NSString).size(withAttributes: attrs).width)
            return w + itemHorizontalPadding
        }

        func groupWidth(_ range: Range<Int>) -> CGFloat {
            guard !range.isEmpty else { return 0 }
            let sum = range.reduce(CGFloat(0)) { $0 + widths[$1] }
            return sum + CGFloat(range.count - 1) * itemSpacing
        }

        // First try to fit every menu cleanly split between left and right, minimizing imbalance
        var bestK: Int?
        var bestDiff: CGFloat = .greatestFiniteMagnitude

        for k in 0...menus.count {
            let lw = groupWidth(0..<k)
            let rw = groupWidth(k..<menus.count)
            if lw > leftBudget { break }
            if rw > rightBudget { continue }
            let diff = abs(lw - rw)
            if diff < bestDiff {
                bestDiff = diff
                bestK = k
            }
        }

        if let k = bestK {
            return MenuLayoutSplit(
                left: Array(menus[0..<k]),
                right: Array(menus[k..<menus.count]),
                overflow: []
            )
        }

        // Doesn't fit without overflow: fill left up to leftBudget, then right up to (rightBudget - moreButtonWidth)
        var leftCount = 0
        var usedLeft: CGFloat = 0
        for i in 0..<menus.count {
            let add = widths[i] + (leftCount > 0 ? itemSpacing : 0)
            if usedLeft + add > leftBudget { break }
            usedLeft += add
            leftCount += 1
        }

        let rightCap = max(0, rightBudget - moreButtonWidth - itemSpacing)
        var rightEnd = leftCount
        var usedRight: CGFloat = 0
        for i in leftCount..<menus.count {
            let add = widths[i] + (rightEnd > leftCount ? itemSpacing : 0)
            if usedRight + add > rightCap { break }
            usedRight += add
            rightEnd += 1
        }

        return MenuLayoutSplit(
            left: Array(menus[0..<leftCount]),
            right: Array(menus[leftCount..<rightEnd]),
            overflow: Array(menus[rightEnd..<menus.count])
        )
    }

    func fetchEntries(menuIndex: Int, pid: pid_t? = nil) -> [AXMenuEntry] {
        let targetPID = pid ?? frontAppPID
        guard targetPID > 0 else { return [] }
        return AccessibilityBridge.menuEntries(for: targetPID, menuIndex: menuIndex)
    }

    func pressItem(menuIndex: Int, path: [Int], pid: pid_t? = nil) {
        let targetPID = pid ?? frontAppPID
        guard targetPID > 0 else { return }
        _ = AccessibilityBridge.pressMenuItem(for: targetPID, menuIndex: menuIndex, path: path)
    }
}
