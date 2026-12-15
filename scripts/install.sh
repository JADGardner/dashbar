#!/usr/bin/env bash
# Builds DashBar.app, installs it to /Applications/DashBar.app, and optionally
# installs a Login LaunchAgent (~/.Library/LaunchAgents/com.jadgardner.dashbar.plist).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh"

DEST="/Applications/DashBar.app"
rm -rf "$DEST"
cp -R "$ROOT/dist/DashBar.app" "$DEST"
echo "Installed $DEST"

if [[ "${1:-}" == "--launch-agent" ]]; then
    PLIST="$HOME/Library/LaunchAgents/com.jadgardner.dashbar.plist"
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.jadgardner.dashbar</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Applications/DashBar.app/Contents/MacOS/DashBar</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>LimitLoadToSessionType</key>
    <array>
        <string>Aqua</string>
    </array>
    <key>StandardOutPath</key>
    <string>$HOME/Library/Logs/dashbar.out.log</string>
    <key>StandardErrorPath</key>
    <string>$HOME/Library/Logs/dashbar.err.log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/com.jadgardner.dashbar" 2>/dev/null || true
    sleep 0.5
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    launchctl kickstart -k "gui/$(id -u)/com.jadgardner.dashbar" 2>/dev/null || true
    echo "Loaded LaunchAgent: $PLIST"
fi
