#!/bin/zsh
set -euo pipefail

CMD="${1:-verify}"

case "$CMD" in
  sbom)
    APP_DIR="$2"
    DIST_DIR="$3"
    mkdir -p "$DIST_DIR"
    cat > "$DIST_DIR/sbom.cdx.json" <<EOF
{
  "bomFormat": "CycloneDX",
  "specVersion": "1.5",
  "version": 1,
  "metadata": {
    "component": {
      "type": "application",
      "name": "ACRev",
      "version": "1.0.0"
    }
  },
  "components": [
    {
      "type": "library",
      "name": "Apple macOS System Frameworks (SwiftUI, AppKit, Foundation, SQLite3, Security, ServiceManagement, UserNotifications, Network, IOKit, OSLog, Carbon, CryptoKit)",
      "licenses": [{ "license": { "id": "LicenseRef-Apple-SDK" } }]
    }
  ]
}
EOF
    echo "==> Generated CycloneDX SBOM: $DIST_DIR/sbom.cdx.json"
    ;;

  sign)
    SRC_APP="$2"
    DST_APP="$3"
    IDENTITY="${ACREV_SIGNING_IDENTITY:-${REVIEWOPS_SIGNING_IDENTITY:-}}"
    if [[ -z "$IDENTITY" ]]; then
      echo "ERROR: ACREV_SIGNING_IDENTITY is not set. Skipping real Developer ID signing."
      echo "Set ACREV_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' to sign."
      exit 1
    fi
    rm -rf "$DST_APP"
    mkdir -p "$(dirname "$DST_APP")"
    cp -R "$SRC_APP" "$DST_APP"
    # Inside-out Hardened Runtime signing (never use --deep when signing)
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$DST_APP/Contents/Helpers/ACRevEngine.app/Contents/MacOS/acrev-engine"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$DST_APP/Contents/Helpers/ACRevEngine.app"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$DST_APP/Contents/Resources/bin/acrev"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$DST_APP"
    echo "==> Signed inside-out with Developer ID + Hardened Runtime: $DST_APP"
    ;;

  notarize)
    APP_DIR="$2"
    DIST_DIR="$3"
    PROFILE="${ACREV_NOTARY_PROFILE:-${REVIEWOPS_NOTARY_PROFILE:-}}"
    if [[ -z "$PROFILE" ]]; then
      echo "ERROR: ACREV_NOTARY_PROFILE is not set."
      exit 1
    fi
    mkdir -p "$DIST_DIR"
    APP_ZIP="$DIST_DIR/ACRev-notarize.zip"
    rm -f "$APP_ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$APP_ZIP"
    xcrun notarytool submit "$APP_ZIP" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$APP_DIR"
    echo "==> Notarized and stapled app bundle: $APP_DIR"
    ;;

  dmg)
    APP_DIR="$2"
    DMG_PATH="$3"
    mkdir -p "$(dirname "$DMG_PATH")"
    STAGING="build/dmg-staging"
    rm -rf "$STAGING" "$DMG_PATH"
    mkdir -p "$STAGING"
    cp -R "$APP_DIR" "$STAGING/"
    ln -s /Applications "$STAGING/Applications"
    hdiutil create -volname "ACRev" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"
    rm -rf "$STAGING"
    (cd "$(dirname "$DMG_PATH")" && shasum -a 256 "$(basename "$DMG_PATH")") > "$DMG_PATH.sha256"
    echo "==> Created DMG: $DMG_PATH"
    cat "$DMG_PATH.sha256"
    ;;

  verify)
    APP_DIR="$2"
    echo "==> Verifying $APP_DIR..."
    test -d "$APP_DIR" || { echo "FAIL: Missing bundle $APP_DIR"; exit 1; }
    plutil -lint "$APP_DIR/Contents/Info.plist"
    plutil -lint "$APP_DIR/Contents/Helpers/ACRevEngine.app/Contents/Info.plist"
    plutil -lint "$APP_DIR/Contents/Library/LaunchAgents/com.reviewops.engine.plist"

    echo "==> Verifying codesign (--deep --strict is safe for verification)..."
    codesign --verify --deep --strict --verbose=2 "$APP_DIR"

    echo "==> Verifying arm64-only slices..."
    for bin in \
      "$APP_DIR/Contents/MacOS/ACRev" \
      "$APP_DIR/Contents/Resources/bin/acrev" \
      "$APP_DIR/Contents/Helpers/ACRevEngine.app/Contents/MacOS/acrev-engine"; do
      ARCHS="$(lipo -archs "$bin")"
      echo "    $bin: $ARCHS"
      [[ "$ARCHS" == "arm64" ]] || { echo "FAIL: Expected arm64 only, got $ARCHS"; exit 1; }
      if otool -L "$bin" | grep -q "/opt/homebrew"; then
        echo "FAIL: Found /opt/homebrew dynamic dependency in $bin"
        exit 1
      fi
    done

    echo "==> Verifying GUI binary links SwiftUI (guards against APFS case-collision)..."
    otool -L "$APP_DIR/Contents/MacOS/ACRev" | grep -q "SwiftUI" || { echo "FAIL: Contents/MacOS/ACRev does not link SwiftUI!"; exit 1; }

    echo "==> Checking entitlements for forbidden flags..."
    ENTS="$(codesign -d --entitlements :- "$APP_DIR" 2>/dev/null || true)"
    for forbidden in "disable-library-validation" "allow-unsigned-executable-memory" "allow-dyld-environment-variables"; do
      if echo "$ENTS" | grep -q "$forbidden"; then
        echo "FAIL: Forbidden entitlement present: $forbidden"
        exit 1
      fi
    done

    echo "==> Bundle verification PASSED (ad-hoc dev signing verified; Developer ID notarization requires release credentials)."
    ;;

  *)
    echo "Usage: $0 {sbom|sign|notarize|dmg|verify} ..."
    exit 2
    ;;
esac
