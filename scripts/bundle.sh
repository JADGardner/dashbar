#!/usr/bin/env bash
# Builds DashBar in release mode, packages dist/DashBar.app, and signs it.
# Uses the "James Local Code Signing" keychain certificate if present (so macOS
# preserves Accessibility / Screen Recording permissions across rebuilds), or
# falls back to ad-hoc signing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/DashBar.app"
BUNDLE_ID="com.jadgardner.dashbar"
VERSION="${DASHBAR_VERSION:-0.1.0}"

cd "$ROOT"

# Work around macOS 27 Command Line Tools omitting Xcode's SwiftUIMacros plugin
if [[ -z "${SDKROOT:-}" && ! -d "/Applications/Xcode.app" ]]; then
    CLT_SDKS="/Library/Developer/CommandLineTools/SDKs"
    if [[ ! -f "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]] && [[ -d "$CLT_SDKS/MacOSX26.5.sdk" ]]; then
        export SDKROOT="$CLT_SDKS/MacOSX26.5.sdk"
    fi
fi

swift build -c release

BIN="$ROOT/.build/release/DashBar"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/DashBar"
chmod +x "$APP/Contents/MacOS/DashBar"

if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>DashBar</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DashBar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>DashBar displays today's upcoming events in the clock dropdown.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>DashBar captures live window thumbnails when hovering over taskbar app icons.</string>
</dict>
</plist>
EOF

IDENTITY="${DASHBAR_SIGN_IDENTITY:-James Local Code Signing}"
if ! security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    IDENTITY="-"
fi

codesign --force --deep --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep --strict "$APP"

echo "Built and signed: $APP (identity: $IDENTITY)"
