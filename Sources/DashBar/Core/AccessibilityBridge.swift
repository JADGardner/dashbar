import AppKit
import ApplicationServices
import CPrivateBridge
import Foundation

struct AXMenuTitle: Identifiable, Equatable {
    let id: Int // 0 = Apple menu, 1 = App menu, 2+ = File, Edit, ...
    let title: String
}

struct AXMenuEntry: Identifiable, Equatable {
    enum Kind: Equatable {
        case item
        case submenu
        case separator
    }

    let id: String // path like "0", "3.1"
    let path: [Int]
    let kind: Kind
    let title: String
    let shortcut: String
    let isEnabled: Bool
    let children: [AXMenuEntry]
}

struct AXMenuBarExtra: Identifiable, Equatable {
    var id: String { "\(pid):\(index):\(identifier)" }
    let pid: pid_t
    let index: Int
    let x: CGFloat
    let width: CGFloat
    let description: String
    let identifier: String
}

enum AccessibilityBridge {
    static var isTrusted: Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func promptForAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    // MARK: - Process lookup

    static func pids(named processName: String) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = db_list_all_pids(&pids, Int32(pids.count))
        guard count > 0 else { return [] }
        var result: [pid_t] = []
        var nameBuf = [CChar](repeating: 0, count: 256)
        for i in 0..<Int(count) {
            let pid = pids[i]
            guard pid > 0 else { continue }
            db_process_name(pid, &nameBuf, Int32(nameBuf.count))
            if String(cString: nameBuf) == processName {
                result.append(pid)
            }
        }
        return result
    }

    // MARK: - Front app menus

    static func menuTitles(for pid: pid_t) -> [AXMenuTitle] {
        guard isTrusted, pid > 0 else { return [] }
        let app = AXUIElementCreateApplication(pid)
        guard let menuBar = copyElement(app, attribute: kAXMenuBarAttribute as CFString),
              let children = copyElementArray(menuBar, attribute: kAXVisibleChildrenAttribute as CFString)
                ?? copyElementArray(menuBar, attribute: kAXChildrenAttribute as CFString) else {
            return []
        }

        var titles: [AXMenuTitle] = []
        for (idx, item) in children.enumerated() {
            let title = copyString(item, attribute: kAXTitleAttribute as CFString) ?? ""
            titles.append(AXMenuTitle(id: idx, title: title))
        }
        return titles
    }

    static func menuEntries(for pid: pid_t, menuIndex: Int) -> [AXMenuEntry] {
        guard isTrusted, pid > 0 else { return [] }
        let app = AXUIElementCreateApplication(pid)
        guard let menu = copyMenu(app: app, menuIndex: menuIndex) else { return [] }
        return readMenuEntries(from: menu, prefix: [], depth: 0)
    }

    @discardableResult
    static func pressMenuItem(for pid: pid_t, menuIndex: Int, path: [Int]) -> Bool {
        guard isTrusted, pid > 0, !path.isEmpty else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let menu = copyMenu(app: app, menuIndex: menuIndex) else { return false }
        return pressItem(in: menu, path: path)
    }

    static func openAppSettings(pid: pid_t) -> Bool {
        guard isTrusted, pid > 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let menu = copyMenu(app: app, menuIndex: 1),
              let items = copyElementArray(menu, attribute: kAXChildrenAttribute as CFString) else {
            return false
        }
        for item in items {
            guard let title = copyString(item, attribute: kAXTitleAttribute as CFString) else { continue }
            if title.hasPrefix("Settings") || title.hasPrefix("Preferences") {
                return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
            }
        }
        return false
    }

    static func hideApp(pid: pid_t) {
        if let running = NSRunningApplication(processIdentifier: pid) {
            running.hide()
            return
        }
        guard isTrusted else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, kAXHiddenAttribute as CFString, kCFBooleanTrue)
    }

    // MARK: - Window focus & cycling

    static func focusWindow(pid: pid_t, windowID: CGWindowID) {
        var foundInAX = false
        if isTrusted {
            let app = AXUIElementCreateApplication(pid)
            if let windows = copyElementArray(app, attribute: kAXWindowsAttribute as CFString) {
                for window in windows {
                    var wid: CGWindowID = 0
                    guard db_ax_get_window_id(window, &wid), wid == windowID else { continue }
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                    foundInAX = true
                    break
                }
            }
        }

        if let running = NSRunningApplication(processIdentifier: pid) {
            running.unhide()
            running.activate(options: [.activateAllWindows])
        }

        if foundInAX {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                let app = AXUIElementCreateApplication(pid)
                if let windows = copyElementArray(app, attribute: kAXWindowsAttribute as CFString) {
                    for window in windows {
                        var wid: CGWindowID = 0
                        if db_ax_get_window_id(window, &wid), wid == windowID {
                            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                            break
                        }
                    }
                }
            }
        }
    }

    /// Cycles standard non-minimized windows of `pid`.
    /// When `reverse == false` raises the backmost window; when `reverse == true` raises the second window.
    /// Returns true if cycled (app had >= 2 windows), false otherwise.
    static func cycleWindows(pid: pid_t, reverse: Bool = false) -> Bool {
        guard isTrusted, pid > 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let windows = copyElementArray(app, attribute: kAXWindowsAttribute as CFString) else {
            return false
        }
        var standardWindows: [AXUIElement] = []
        for window in windows {
            let subrole = copyString(window, attribute: kAXSubroleAttribute as CFString)
            let minimized = copyBool(window, attribute: kAXMinimizedAttribute as CFString) ?? false
            if subrole == (kAXStandardWindowSubrole as String) && !minimized {
                standardWindows.append(window)
            }
        }
        guard standardWindows.count >= 2 else { return false }
        let target = reverse ? standardWindows[1] : standardWindows[standardWindows.count - 1]
        AXUIElementSetAttributeValue(target, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(target, kAXRaiseAction as CFString)
        return true
    }

    /// Triggers "New Window" (or "New" / "New Finder Window" / "New Document") from the app's File menu.
    static func openNewWindow(pid: pid_t) -> Bool {
        guard isTrusted, pid > 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let fileMenu = copyMenu(app: app, menuIndex: 2),
              let items = copyElementArray(fileMenu, attribute: kAXChildrenAttribute as CFString) else {
            return false
        }
        // Prefer an explicit "New Window" match first, then any "New ..." item
        var fallback: AXUIElement?
        for item in items {
            guard let title = copyString(item, attribute: kAXTitleAttribute as CFString) else { continue }
            let enabled = copyBool(item, attribute: kAXEnabledAttribute as CFString) ?? true
            guard enabled else { continue }
            let lower = title.lowercased()
            if lower == "new window" || lower == "new finder window" || lower.hasPrefix("new window") {
                return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
            }
            if fallback == nil && (lower == "new" || lower.hasPrefix("new ")) && !lower.contains("tab") {
                fallback = item
            }
        }
        if let fallback {
            return AXUIElementPerformAction(fallback, kAXPressAction as CFString) == .success
        }
        return false
    }

    /// Returns the exact count of real user windows (kAXStandardWindowSubrole) for `pid`,
    /// excluding omnibox popups, toolbars, and offscreen helper windows. Returns nil if AX unavailable.
    static func standardWindowCount(for pid: pid_t) -> Int? {
        guard isTrusted, pid > 0 else { return nil }
        let app = AXUIElementCreateApplication(pid)
        guard let windows = copyElementArray(app, attribute: kAXWindowsAttribute as CFString) else {
            return nil
        }
        var count = 0
        for window in windows {
            if copyString(window, attribute: kAXSubroleAttribute as CFString) == (kAXStandardWindowSubrole as String) {
                count += 1
            }
        }
        return count
    }

    static func closeWindow(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard isTrusted, pid > 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let windows = copyElementArray(app, attribute: kAXWindowsAttribute as CFString) else {
            return false
        }
        for window in windows {
            var wid: CGWindowID = 0
            guard db_ax_get_window_id(window, &wid), wid == windowID else { continue }
            if let closeButton = copyElement(window, attribute: kAXCloseButtonAttribute as CFString) {
                return AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success
            }
        }
        return false
    }

    // MARK: - Dock notification badges

    static func dockBadges() -> [String: String] {
        guard isTrusted else { return [:] }
        guard let dockPID = pids(named: "Dock").first else { return [:] }
        let dock = AXUIElementCreateApplication(dockPID)
        guard let lists = copyElementArray(dock, attribute: kAXChildrenAttribute as CFString) else {
            return [:]
        }
        var badges: [String: String] = [:]
        for list in lists {
            guard let items = copyElementArray(list, attribute: kAXChildrenAttribute as CFString) else { continue }
            for item in items {
                guard let label = copyString(item, attribute: "AXStatusLabel" as CFString),
                      !label.isEmpty else { continue }
                var urlValue: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &urlValue) == .success,
                      let url = urlValue as? URL,
                      let bundle = Bundle(url: url),
                      let bundleID = bundle.bundleIdentifier else {
                    continue
                }
                badges[bundleID] = label
            }
        }
        return badges
    }

    // MARK: - Menu bar extras (macOS system items, screen recording, 3rd-party tray icons)

    static func menuBarExtras(for pids: [pid_t]) -> [AXMenuBarExtra] {
        guard isTrusted else { return [] }
        var results: [AXMenuBarExtra] = []
        for pid in pids where pid > 0 {
            guard let items = copyExtras(pid: pid) else { continue }
            for (idx, item) in items.enumerated() {
                let pos = copyPoint(item, attribute: kAXPositionAttribute as CFString) ?? .zero
                let size = copySize(item, attribute: kAXSizeAttribute as CFString) ?? .zero
                let button = extraButton(for: item)
                let desc = copyString(button, attribute: kAXDescriptionAttribute as CFString) ?? ""
                let ident = copyString(button, attribute: kAXIdentifierAttribute as CFString) ?? ""
                results.append(AXMenuBarExtra(
                    pid: pid,
                    index: idx,
                    x: pos.x,
                    width: size.width,
                    description: desc,
                    identifier: ident
                ))
            }
        }
        return results
    }

    @discardableResult
    static func pressMenuBarExtra(pid: pid_t, index: Int) -> Bool {
        guard isTrusted, pid > 0, let items = copyExtras(pid: pid), index < items.count else { return false }
        let button = extraButton(for: items[index])
        if AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
            return true
        }
        return AXUIElementPerformAction(button, kAXShowMenuAction as CFString) == .success
    }

    static func menuBarExtraEntries(pid: pid_t, index: Int) -> [AXMenuEntry] {
        guard isTrusted, pid > 0, let menu = copyExtraMenu(pid: pid, index: index) else { return [] }
        return readMenuEntries(from: menu, prefix: [], depth: 0)
    }

    @discardableResult
    static func pressMenuBarExtraItem(pid: pid_t, index: Int, path: [Int]) -> Bool {
        guard isTrusted, pid > 0, !path.isEmpty, let menu = copyExtraMenu(pid: pid, index: index) else {
            return false
        }
        return pressItem(in: menu, path: path)
    }

    static func pressSystemMenuExtra(suffix: String) {
        let sysPids = systemMenuBarPIDs()
        let targetID = "com.apple.menuextra.\(suffix)"
        let extras = menuBarExtras(for: sysPids)
        if let match = extras.first(where: { $0.identifier == targetID })
            ?? extras.first(where: { $0.identifier.localizedCaseInsensitiveContains(suffix) })
            ?? extras.first(where: { $0.description.localizedCaseInsensitiveContains(suffix) }) {
            // Dispatch after the current mouse event settles so macOS system popovers
            // (Control Center, Notification Center) aren't immediately dismissed by the click.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                _ = pressMenuBarExtra(pid: match.pid, index: match.index)
            }
        }
    }

    static func systemMenuBarPIDs() -> [pid_t] {
        var found: [pid_t] = []
        for bid in ["com.apple.MenuBarAgent", "com.apple.controlcenter"] {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bid) where !app.isTerminated {
                if !found.contains(app.processIdentifier) {
                    found.append(app.processIdentifier)
                }
            }
        }
        for name in ["MenuBarAgent", "ControlCenter"] {
            for pid in pids(named: name) where !found.contains(pid) {
                found.append(pid)
            }
        }
        return found
    }

    // MARK: - Private AX helpers

    private static func copyExtras(pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        guard let extras = copyElement(app, attribute: kAXExtrasMenuBarAttribute as CFString) else {
            return nil
        }
        return copyElementArray(extras, attribute: kAXChildrenAttribute as CFString)
    }

    private static func extraButton(for item: AXUIElement) -> AXUIElement {
        if copyString(item, attribute: kAXRoleAttribute as CFString) == (kAXGroupRole as String),
           let children = copyElementArray(item, attribute: kAXChildrenAttribute as CFString),
           let first = children.first {
            return first
        }
        return item
    }

    private static func copyExtraMenu(pid: pid_t, index: Int) -> AXUIElement? {
        guard let items = copyExtras(pid: pid), index < items.count else { return nil }
        let button = extraButton(for: items[index])
        return copyElementArray(button, attribute: kAXChildrenAttribute as CFString)?.first
    }

    private static func copyMenu(app: AXUIElement, menuIndex: Int) -> AXUIElement? {
        guard let menuBar = copyElement(app, attribute: kAXMenuBarAttribute as CFString),
              let barItems = copyElementArray(menuBar, attribute: kAXVisibleChildrenAttribute as CFString)
                ?? copyElementArray(menuBar, attribute: kAXChildrenAttribute as CFString),
              menuIndex >= 0, menuIndex < barItems.count else {
            return nil
        }
        let barItem = barItems[menuIndex]
        return copyElementArray(barItem, attribute: kAXChildrenAttribute as CFString)?.first
    }

    private static func readMenuEntries(from menu: AXUIElement, prefix: [Int], depth: Int) -> [AXMenuEntry] {
        guard depth <= 1,
              let items = copyElementArray(menu, attribute: kAXChildrenAttribute as CFString) else {
            return []
        }

        var entries: [AXMenuEntry] = []
        var prevTitle = ""
        var prevShortcut = ""

        for (idx, item) in items.enumerated() {
            let path = prefix + [idx]
            let id = path.map(String.init).joined(separator: ".")
            let title = copyString(item, attribute: kAXTitleAttribute as CFString) ?? ""
            let role = copyString(item, attribute: kAXRoleAttribute as CFString) ?? ""

            if title.isEmpty || role == "AXSeparatorMenuItem" {
                if let last = entries.last, last.kind != .separator {
                    entries.append(AXMenuEntry(id: id, path: path, kind: .separator, title: "", shortcut: "", isEnabled: false, children: []))
                }
                continue
            }

            let shortcut = formatShortcut(for: item)
            let enabled = copyBool(item, attribute: kAXEnabledAttribute as CFString) ?? true

            // Deduplicate Option-key alternate items (e.g. "Restart…" followed by "Restart")
            if title == prevTitle { continue }
            if prevTitle.hasSuffix("…") {
                let base = String(prevTitle.dropLast())
                if title == base { continue }
                if !shortcut.isEmpty && title.hasPrefix(base + " ") && stripModifiers(shortcut) == stripModifiers(prevShortcut) {
                    continue
                }
            }

            let submenus = copyElementArray(item, attribute: kAXChildrenAttribute as CFString)
            if let sub = submenus?.first, copyString(sub, attribute: kAXRoleAttribute as CFString) == (kAXMenuRole as String) {
                let children = depth == 0 ? readMenuEntries(from: sub, prefix: path, depth: depth + 1) : []
                entries.append(AXMenuEntry(id: id, path: path, kind: .submenu, title: title, shortcut: "", isEnabled: enabled, children: children))
            } else {
                entries.append(AXMenuEntry(id: id, path: path, kind: .item, title: title, shortcut: shortcut, isEnabled: enabled, children: []))
            }

            prevTitle = title
            prevShortcut = shortcut
        }

        // Trim trailing separator
        if entries.last?.kind == .separator {
            entries.removeLast()
        }
        return entries
    }

    private static func pressItem(in menu: AXUIElement, path: [Int]) -> Bool {
        var currentMenu = menu
        for (step, index) in path.enumerated() {
            guard let items = copyElementArray(currentMenu, attribute: kAXChildrenAttribute as CFString),
                  index >= 0, index < items.count else {
                return false
            }
            let item = items[index]
            if step == path.count - 1 {
                return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
            }
            guard let sub = copyElementArray(item, attribute: kAXChildrenAttribute as CFString)?.first else {
                return false
            }
            currentMenu = sub
        }
        return false
    }

    private static func formatShortcut(for item: AXUIElement) -> String {
        guard let char = copyString(item, attribute: kAXMenuItemCmdCharAttribute as CFString),
              !char.isEmpty else {
            return ""
        }
        let mods = copyInt(item, attribute: kAXMenuItemCmdModifiersAttribute as CFString) ?? 0
        // AXMenuItemModifiers bitmask: 0 = Cmd, 1 = Shift, 2 = Option, 4 = Control, 8 = No Cmd
        var out = ""
        if (mods & 4) != 0 { out += "⌃" }
        if (mods & 2) != 0 { out += "⌥" }
        if (mods & 1) != 0 { out += "⇧" }
        if (mods & 8) == 0 { out += "⌘" }
        out += char
        return out
    }

    private static func stripModifiers(_ s: String) -> String {
        s.replacingOccurrences(of: "⌃", with: "")
            .replacingOccurrences(of: "⌥", with: "")
            .replacingOccurrences(of: "⇧", with: "")
            .replacingOccurrences(of: "⌘", with: "")
    }

    private static func copyElement(_ element: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success, let value else {
            return nil
        }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func copyElementArray(_ element: AXUIElement, attribute: CFString) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let array = value as? [AXUIElement] else {
            return nil
        }
        return array
    }

    private static func copyString(_ element: AXUIElement, attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private static func copyBool(_ element: AXUIElement, attribute: CFString) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    private static func copyInt(_ element: AXUIElement, attribute: CFString) -> Int? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return (value as? NSNumber)?.intValue
    }

    private static func copyPoint(_ element: AXUIElement, attribute: CFString) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func copySize(_ element: AXUIElement, attribute: CFString) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }
}
