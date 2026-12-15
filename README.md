# DashBar

A native Swift **GNOME Dash to Panel–style top taskbar for macOS** — built from scratch as a single lightweight AppKit/SwiftUI application.

DashBar unifies pinned & running apps, live window hover previews, notch-aware application menus, system status widgets, and a macOS screen-recording stop button into one clean frosted-glass top bar across all connected displays.

## Features

- **Pinned & Running App Taskbar** — Event-driven (`NSWorkspace`) app strip with focused/running underlines, Dock notification badges, click-to-focus/cycle/hide, and right-click context menus (Pin/Unpin, Settings, Hide, Quit).
- **Live Window Hover Previews** — Fast in-memory `ScreenCaptureKit` window thumbnails on hover, with a single race-free hover state machine, click-to-focus, and per-window close buttons.
- **Notch-Aware App Menus (`File / Edit / View…`)** — Automatically measured and split around the MacBook notch **per display**, with strict non-overlapping layout zones and `»` overflow.
- **Launcher & Hidden Menu Bar Apps** — Left-click for Applications, the Apple menu, and a collapsible **Menu Bar Apps** list for third-party tray icons (Tailscale, Bitwarden, etc.); right-click for the Apps launcher.
- **Never Lose Native System Indicators** —
  - **Screen Recording Stop Button** (`■ 0:12`) appears automatically whenever macOS screen recording is active; clicking it stops the recording.
  - **Microphone / Camera Privacy Dot** (CoreAudio + CoreMediaIO) with a popup naming apps using the mic.
  - **Transient macOS Status Icons** (Focus, Now Playing, Screen Mirroring, Timer, VPN, Bluetooth, etc.) forwarded from `MenuBarAgent` / `ControlCenter`.
  - **Interactive Popups** for Clock (Notification Centre, interactive monthly calendar, EventKit today's events, world clocks), Volume (CoreAudio slider, mute, output switcher, scroll-wheel volume), Wi-Fi (status, IP, toggle), Battery, and Control Center.
- **Multi-Monitor & Per-Display Scale** — Independent `NSPanel` per `NSScreen` with per-display scale sliders in Settings and zero rebuild flicker on unlock/wake.
- **Safe Native Menu Bar Suppression** — Optionally hides the native macOS menu bar behind DashBar (`SLSSetMenuBarInsetAndAlpha`, loaded dynamically via `dlsym`) and always restores it on quit, signal (`SIGINT`/`SIGTERM`), or via the built-in **"Reveal macOS Menu Bar (8s)"** escape hatch.

## Requirements

- macOS 14 (Sonoma) or later (Apple Silicon or Intel)
- Swift 6 toolchain (Xcode Command Line Tools: `xcode-select --install`)

## Build & Install

```bash
git clone https://github.com/JADGardner/dashbar.git
cd dashbar
chmod +x scripts/bundle.sh scripts/install.sh
./scripts/install.sh
open /Applications/DashBar.app
```

To start automatically at login:

```bash
./scripts/install.sh --launch-agent
```

## Permissions

Open **Launcher → DashBar Settings…** to check and grant permissions:

1. **Accessibility** — Front app menus, third-party menu bar apps, Dock badges, window cycling, and the screen recording stop button.
2. **Screen Recording** — Live window hover preview thumbnails.
3. **Calendar** *(optional)* — Today's upcoming events in the clock dropdown.

> **Tip:** In **System Settings → Control Center**, set *Automatically hide and show the menu bar* to **Never** so the native menu bar stays behind DashBar rather than sliding in over it.

## Configuration

Settings are saved to `~/.config/dashbar/config.json` (and can be edited live via **DashBar Settings…**). On first launch, DashBar also automatically imports existing `pinned.txt`, `clocks.txt`, `display_scales.txt`, and launcher icons from `~/.config/sketchybar` if present.

## License

MIT
