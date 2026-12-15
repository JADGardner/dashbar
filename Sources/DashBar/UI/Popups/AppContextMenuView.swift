import SwiftUI

struct AppContextMenuView: View {
    let app: TaskbarApp
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onHide: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            PopupSectionHeader(title: app.name.uppercased())

            PopupRowButton(
                title: app.isPinned ? "Unpin from Taskbar" : "Pin to Taskbar",
                systemImage: app.isPinned ? "pin.slash" : "pin"
            ) {
                onTogglePin()
            }

            if app.isRunning {
                PopupRowButton(title: "Settings…", systemImage: "gearshape") {
                    onOpenSettings()
                }
                PopupRowButton(title: "Hide", systemImage: "eye.slash") {
                    onHide()
                }
                if app.bundleID != "com.apple.finder" {
                    PopupDivider()
                    PopupRowButton(title: "Quit", systemImage: "xmark.circle", isDestructive: true) {
                        onQuit()
                    }
                }
            }
        }
        .frame(width: 204)
    }
}
