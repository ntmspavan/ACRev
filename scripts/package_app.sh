#!/bin/zsh
set -euo pipefail

CONFIG="${1:-debug}"
APP_DIR="${2:-build/dev/ReviewOps-Dev.app}"
BUNDLE_ID="${3:-com.reviewops.app.dev}"
VERSION="${4:-1.0.1}"

BIN_DIR="$(DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}" swift build --disable-sandbox --arch arm64 -c "$CONFIG" --show-bin-path)"
ENGINE_APP="$APP_DIR/Contents/Helpers/ReviewOpsEngine.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources/bin"
mkdir -p "$APP_DIR/Contents/Library/LaunchAgents"
mkdir -p "$ENGINE_APP/Contents/MacOS"
mkdir -p "$ENGINE_APP/Contents/Resources"

# Copy executables (CLI placed in Contents/Resources/bin/reviewops to avoid APFS case-collision with Contents/MacOS/ReviewOps)
cp "$BIN_DIR/ReviewOps" "$APP_DIR/Contents/MacOS/ReviewOps"
cp "$BIN_DIR/reviewops-cli" "$APP_DIR/Contents/Resources/bin/reviewops"
cp "$BIN_DIR/reviewops-engine" "$ENGINE_APP/Contents/MacOS/reviewops-engine"
chmod 755 "$APP_DIR/Contents/MacOS/ReviewOps" "$APP_DIR/Contents/Resources/bin/reviewops" "$ENGINE_APP/Contents/MacOS/reviewops-engine"

# Strip symbols on release builds prior to signing (preserves private build dir symbols)
if [[ "$CONFIG" == "release" ]]; then
  strip -S -x "$APP_DIR/Contents/MacOS/ReviewOps" || true
  strip -S -x "$APP_DIR/Contents/Resources/bin/reviewops" || true
  strip -S -x "$ENGINE_APP/Contents/MacOS/reviewops-engine" || true
fi

# Bundle ReviewOPS logo assets (cropped icon PNG + full wordmark JPG)
cp "assets/reviewops_icon_source.png" "$APP_DIR/Contents/Resources/ReviewOpsIcon.png"
cp "assets/reviewops_wordmark.jpg" "$APP_DIR/Contents/Resources/ReviewOpsWordmark.jpg"
cp "assets/reviewops_icon_source.png" "$ENGINE_APP/Contents/Resources/ReviewOpsIcon.png"

# Generate native macOS AppIcon.icns directly (no iconutil sandbox dependency)
DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}" swift scripts/generate_icon.swift "$APP_DIR/Contents/Resources/AppIcon.icns" "assets/reviewops_icon_source.png"
cp "$APP_DIR/Contents/Resources/AppIcon.icns" "$ENGINE_APP/Contents/Resources/AppIcon.icns"

# Third-party notices
cat > "$APP_DIR/Contents/Resources/THIRD_PARTY_NOTICES.txt" <<EOF
ReviewOps ${VERSION} — Third-Party Notices

This build links exclusively against Apple macOS system frameworks
(SwiftUI, AppKit, Foundation, SQLite3, Security, ServiceManagement,
UserNotifications, Network, IOKit, OSLog, Carbon, CryptoKit).
Zero third-party static libraries are bundled.
SQLite is in the public domain.
EOF

GITHUB_OAUTH_CLIENT_ID="${REVIEWOPS_GITHUB_CLIENT_ID:-}"

# Main app Info.plist
cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>ReviewOps</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>ReviewOps</string>
    <key>CFBundleDisplayName</key>
    <string>ReviewOps</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>ReviewOpsGitHubClientID</key>
    <string>${GITHUB_OAUTH_CLIENT_ID}</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.reviewops.deeplink</string>
            <key>CFBundleURLSchemes</key>
            <array>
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
    <string>reviewops-engine</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}.engine</string>
    <key>CFBundleName</key>
    <string>ReviewOps Engine</string>
    <key>CFBundleDisplayName</key>
    <string>ReviewOps Engine</string>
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
    <string>Contents/Helpers/ReviewOpsEngine.app/Contents/MacOS/reviewops-engine</string>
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
codesign --force --sign - "$ENGINE_APP/Contents/MacOS/reviewops-engine"
codesign --force --sign - "$ENGINE_APP"
codesign --force --sign - "$APP_DIR/Contents/Resources/bin/reviewops"
codesign --force --sign - "$APP_DIR"

echo "==> Packaged and ad-hoc signed: $APP_DIR"
