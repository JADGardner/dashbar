# DashBar

A native Swift **GNOME Dash to Panel–style taskbar for macOS** — built from scratch as a single lightweight AppKit/SwiftUI application.

DashBar unifies pinned & running apps, live window hover previews, notch-aware application menus, launcher fuzzy search, and full macOS system indicators into one crisp frosted-glass bar across all connected displays.

## Features

- **Pinned & Running App Taskbar**
  - Event-driven (`NSWorkspace`) app strip with focused/running underlines (segmented when an app has 2+ open windows) and Dock notification badges.
  - **Left-click:** activate, cycle windows, or hide; **Middle-click:** open a new window; **Scroll wheel:** cycle through the app's windows; **Right-click:** Pin/Unpin, Settings, Hide, Quit.
  - **Drag & Drop:** drag icons to reorder pinned apps (or drag a running app into the pinned zone to pin it); drag files over an app icon to raise the app or drop files directly onto it to open them.
- **Live Window Hover Previews** — Fast in-memory `ScreenCaptureKit` window thumbnails on hover, with a single race-free state machine, click-to-focus, and per-window close buttons.
- **Notch-Aware App Menus (`File / Edit / View…`)** — Automatically measured and split around the MacBook notch **per display**, with strict non-overlapping layout zones and `»` overflow.
- **Launcher with Fuzzy App Search & Menu Bar Apps** — Click the launcher and start typing immediately to fuzzy-search & launch installed apps, or browse Applications, the Apple menu, and third-party **Menu Bar Apps** (Tailscale, Bitwarden, etc.).
- **Never Lose Native System Indicators**
  - **Screen Recording Stop Button** (`■ 0:12`) appears automatically whenever macOS screen recording is active; clicking it stops the recording.
  - **Microphone / Camera Privacy Dot** (CoreAudio + CoreMediaIO) with a popup listing apps using the mic.
  - **Transient macOS Status Icons** (Focus, Now Playing, Screen Mirroring, Timer, VPN, Bluetooth, etc.) forwarded from `MenuBarAgent` / `ControlCenter`.
  - **Optional Widgets (toggleable in Settings):** Keep Awake ("Caffeine") coffee-cup toggle with timed presets (IOKit power assertions), Now Playing media pill (with play/pause/skip), compact CPU & RAM readout (native Mach kernel stats), and Bluetooth / AirPods battery indicator.
  - **Interactive Popups** for Clock (Notification Centre, interactive monthly calendar, EventKit today's events, world clocks), Volume (CoreAudio slider, mute, output switcher, scroll-wheel volume), Wi-Fi (status, IP, toggle), Battery, and Control Center.
- **Top or Bottom Placement & Multi-Monitor Scaling** — Independent `NSPanel` per `NSScreen` with per-display scale sliders, zero unlock flicker, and a **Top vs. Bottom** toggle (Bottom mode leaves macOS's native top menu bar completely untouched).
- **Built-in Launch at Login** — One-click toggle inside **DashBar Settings…** powered by `SMAppService.mainApp`.

## Requirements

- macOS 14 (Sonoma) or later (Apple Silicon or Intel)
- Swift 6 toolchain (Xcode Command Line Tools: `xcode-select --install`)

## Build & Install

```bash
git clone https://github.com/JADGardner/dashbar.git
cd dashbar
./scripts/install.sh
open /Applications/DashBar.app
```

Then open **Launcher → DashBar Settings…** and toggle **Launch DashBar at login**.

## Permissions

Open **Launcher → DashBar Settings…** to check and grant permissions:

1. **Accessibility** — Front app menus, third-party menu bar apps, Dock badges, window cycling, and the screen recording stop button.
2. **Screen Recording** — Live window hover preview thumbnails.
3. **Calendar** *(optional)* — Today's upcoming events in the clock dropdown.

> **Tip (Top mode):** In **System Settings → Control Center**, set *Automatically hide and show the menu bar* to **Never** so the native menu bar stays behind DashBar rather than sliding in over it.

## Configuration

Settings live in `~/.config/dashbar/config.json` and can be edited live via **DashBar Settings…**. On first launch, DashBar also imports existing `pinned.txt`, `clocks.txt`, `display_scales.txt`, and launcher icons from `~/.config/sketchybar` if present.

## Releasing

Pushing a version tag (e.g. `git tag v0.1.0 && git push --tags`) triggers [release.yml](.github/workflows/release.yml), which builds `DashBar.app`, packages `DashBar-<version>.dmg` + SHA-256 checksum, generates a Homebrew Cask (`dashbar.rb`), and publishes a GitHub Release.

## License

MIT
