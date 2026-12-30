#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Railbar"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_PATH="$DIST_DIR/${APP_NAME}.dmg"
ICON_ICNS="$ROOT_DIR/Resources/AppIcon.icns"

cd "$ROOT_DIR"

# 1. Generate AppIcon.icns if needed
if [ ! -f "$ICON_ICNS" ]; then
    mkdir -p "$ROOT_DIR/Resources" "$ROOT_DIR/.build"
    TMP_ICONSET="$ROOT_DIR/.build/${APP_NAME}.iconset"
    rm -rf "$TMP_ICONSET"
    swift "$ROOT_DIR/scripts/make-icon.swift" "$TMP_ICONSET"
    iconutil -c icns "$TMP_ICONSET" -o "$ICON_ICNS"
    rm -rf "$TMP_ICONSET"
fi

# 2. Build release binary (Universal arm64 + x86_64 if supported, else native)
if swift build -c release --disable-sandbox --arch arm64 --arch x86_64 2>/dev/null; then
    BIN_DIR="$(swift build -c release --disable-sandbox --arch arm64 --arch x86_64 --show-bin-path)"
    BIN_PATH="$BIN_DIR/$APP_NAME"
    echo "Built Universal binary (arm64 + x86_64)"
else
    swift build -c release --disable-sandbox
    BIN_DIR="$(swift build -c release --disable-sandbox --show-bin-path)"
    BIN_PATH="$BIN_DIR/$APP_NAME"
    echo "Built native binary"
fi

# 3. Assemble .app bundle
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
if [ -d "$ROOT_DIR/Resources" ]; then
    cp -R "$ROOT_DIR/Resources/"* "$APP_BUNDLE/Contents/Resources/" 2>/dev/null || true
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>fr</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>Railbar</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleIdentifier</key>
    <string>fr.mosdev.railbar</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Railbar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.6.2</string>
    <key>CFBundleVersion</key>
    <string>10</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Railbar lit l'événement de votre train en cours pour détecter automatiquement votre voiture, votre place et votre gare de descente.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Railbar lit l'événement de votre train en cours pour détecter automatiquement votre voiture, votre place et votre gare de descente.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSExceptionDomains</key>
        <dict>
            <key>wifi.sncf</key>
            <dict>
                <key>NSExceptionAllowsInsecureHTTPLoads</key>
                <true/>
            </dict>
            <key>wifi.intercites.sncf</key>
            <dict>
                <key>NSExceptionAllowsInsecureHTTPLoads</key>
                <true/>
            </dict>
            <key>ouifi.sncf</key>
            <dict>
                <key>NSExceptionAllowsInsecureHTTPLoads</key>
                <true/>
            </dict>
        </dict>
    </dict>
</dict>
</plist>
PLIST

plutil -lint "$APP_BUNDLE/Contents/Info.plist" >/dev/null

# 4. Ad-hoc codesign (clean signature for sharing via AirDrop / DMG)
codesign --force --deep --sign - "$APP_BUNDLE"

# 5. Build shareable .dmg with Applications shortcut (optional flag --dmg)
if [ "${1:-}" = "--dmg" ]; then
    STAGING="$ROOT_DIR/.build/${APP_NAME}-dmg"
    rm -rf "$STAGING" "$DMG_PATH"
    mkdir -p "$STAGING"
    cp -R "$APP_BUNDLE" "$STAGING/"
    ln -s /Applications "$STAGING/Applications"
    hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH" >/dev/null
    rm -rf "$STAGING"
    # Apply AppIcon directly onto the .dmg file icon in Finder (pass paths via env, no code interpolation)
    ICON_PATH="$ICON_ICNS" TARGET_DMG="$DMG_PATH" swift -e '
        import AppKit
        let env = ProcessInfo.processInfo.environment
        if let iconPath = env["ICON_PATH"], let dmgPath = env["TARGET_DMG"],
           let img = NSImage(contentsOfFile: iconPath) {
            NSWorkspace.shared.setIcon(img, forFile: dmgPath, options: [])
        }
    '
    touch "$APP_BUNDLE" "$DMG_PATH"
    (cd "$DIST_DIR" && shasum -a 256 "${APP_NAME}.dmg" > "${APP_NAME}.dmg.sha256")
    echo "Built $DMG_PATH"
fi

echo "Built $APP_BUNDLE"
