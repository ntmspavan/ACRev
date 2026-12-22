#!/bin/zsh
set -euo pipefail

CONFIG="${1:-debug}"
APP_DIR="${2:-build/dev/ACRev-Dev.app}"
BUNDLE_ID="${3:-com.reviewops.app.dev}"
VERSION="${4:-1.1.0}"

BIN_DIR="$(DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}" swift build --disable-sandbox --arch arm64 -c "$CONFIG" --show-bin-path)"
ENGINE_APP="$APP_DIR/Contents/Helpers/ACRevEngine.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources/bin"
mkdir -p "$APP_DIR/Contents/Library/LaunchAgents"
mkdir -p "$ENGINE_APP/Contents/MacOS"
mkdir -p "$ENGINE_APP/Contents/Resources"

# Copy executables (CLI placed in Contents/Resources/bin/acrev to avoid APFS case-collision with Contents/MacOS/ACRev)
cp "$BIN_DIR/ACRev" "$APP_DIR/Contents/MacOS/ACRev"
cp "$BIN_DIR/acrev-cli" "$APP_DIR/Contents/Resources/bin/acrev"
cp "$BIN_DIR/acrev-engine" "$ENGINE_APP/Contents/MacOS/acrev-engine"
chmod 755 "$APP_DIR/Contents/MacOS/ACRev" "$APP_DIR/Contents/Resources/bin/acrev" "$ENGINE_APP/Contents/MacOS/acrev-engine"

# Strip symbols on release builds prior to signing (preserves private build dir symbols)
if [[ "$CONFIG" == "release" ]]; then
  strip -S -x "$APP_DIR/Contents/MacOS/ACRev" || true
  strip -S -x "$APP_DIR/Contents/Resources/bin/acrev" || true
  strip -S -x "$ENGINE_APP/Contents/MacOS/acrev-engine" || true
fi

# Bundle ACRev logo assets (cropped icon PNG + full wordmark JPG)
cp "assets/acrev_icon_source.png" "$APP_DIR/Contents/Resources/ACRevIcon.png"
cp "assets/acrev_wordmark.jpg" "$APP_DIR/Contents/Resources/ACRevWordmark.jpg"
cp "assets/acrev_icon_source.png" "$ENGINE_APP/Contents/Resources/ACRevIcon.png"

# Generate native macOS AppIcon.icns directly (no iconutil sandbox dependency)
DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}" swift scripts/generate_icon.swift "$APP_DIR/Contents/Resources/AppIcon.icns" "assets/acrev_icon_source.png"
cp "$APP_DIR/Contents/Resources/AppIcon.icns" "$ENGINE_APP/Contents/Resources/AppIcon.icns"

cp -R skills "$APP_DIR/Contents/Resources/skills"
cp -R skills "$ENGINE_APP/Contents/Resources/skills"

# Third-party notices
cat > "$APP_DIR/Contents/Resources/THIRD_PARTY_NOTICES.txt" <<EOF
ACRev ${VERSION} — Third-Party Notices

This build links exclusively against Apple macOS system frameworks
(SwiftUI, AppKit, Foundation, SQLite3, Security, ServiceManagement,
UserNotifications, Network, IOKit, OSLog, Carbon, CryptoKit).
Zero third-party static libraries are bundled.
SQLite is in the public domain.
EOF

GITHUB_OAUTH_CLIENT_ID="${ACREV_GITHUB_CLIENT_ID:-${REVIEWOPS_GITHUB_CLIENT_ID:-}}"

# Main app Info.plist
cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>ACRev</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>ACRev</string>
    <key>CFBundleDisplayName</key>
    <string>ACRev</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>ACRevGitHubClientID</key>
    <string>${GITHUB_OAUTH_CLIENT_ID}</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.reviewops.deeplink</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>acrev</string>
                <string>reviewops</string>
            </array>
        </dict>
    </array>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

# Nested background-only engine helper app Info.plist (enables UNUserNotificationCenter & Login Items identity)
cat > "$ENGINE_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>acrev-engine</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}.engine</string>
    <key>CFBundleName</key>
    <string>ACRev Engine</string>
    <key>CFBundleDisplayName</key>
    <string>ACRev Engine</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

# SMAppService LaunchAgent plist using bundle-relative BundleProgram
cat > "$APP_DIR/Contents/Library/LaunchAgents/com.reviewops.engine.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${BUNDLE_ID}.engine</string>
    <key>BundleProgram</key>
    <string>Contents/Helpers/ACRevEngine.app/Contents/MacOS/acrev-engine</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Background</string>
</dict>
</plist>
EOF

# Ad-hoc sign inside-out so arm64 does not SIGKILL unsigned Mach-O binaries
codesign --force --sign - "$ENGINE_APP/Contents/MacOS/acrev-engine"
codesign --force --sign - "$ENGINE_APP"
codesign --force --sign - "$APP_DIR/Contents/Resources/bin/acrev"
codesign --force --sign - "$APP_DIR"

echo "==> Packaged and ad-hoc signed: $APP_DIR"
