#!/bin/bash
# Rebuilds "Claude Awake.app" next to install.command.
# Universal binary (Apple Silicon + Intel). The install/uninstall scripts are also
# copied into the bundle, so the menu still works after the app is moved to /Applications.
set -e
cd "$(dirname "$0")/.."
APP="Claude Awake.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
TMP="$(mktemp -d)"
SRC=(app/main.swift app/Overlay.swift app/Geometry.swift app/SVGPath.swift app/Sound.swift app/SelfTest.swift)
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -o "$TMP/arm64" "${SRC[@]}"
swiftc -O -swift-version 5 -target x86_64-apple-macos13.0 -o "$TMP/x86_64" "${SRC[@]}"
lipo -create -output "$APP/Contents/MacOS/ClaudeAwake" "$TMP/arm64" "$TMP/x86_64"
rm -rf "$TMP"
cp install.command uninstall.command watch.sh "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/Resources/"*.command "$APP/Contents/Resources/watch.sh"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.elyagol.claude-awake</string>
  <key>CFBundleName</key><string>Claude Awake</string>
  <key>CFBundleExecutable</key><string>ClaudeAwake</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "built $APP"
