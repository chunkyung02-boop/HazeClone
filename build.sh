#!/bin/bash
# Builds HazeClone.app with swiftc (no Xcode project needed).
set -euo pipefail

cd "$(dirname "$0")"

APP="HazeClone.app"
BIN="HazeClone"
BUNDLE_ID="com.example.hazeclone"
VERSION="1.2.0"

echo "==> Cleaning"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Compiling"
# Build a universal binary when both arch slices are available; otherwise the
# host arch. swiftc picks the SDK automatically.
swiftc -O \
    -target "$(uname -m)-apple-macosx11.0" \
    Sources/*.swift \
    -framework Cocoa -framework CoreGraphics \
    -framework Carbon -framework ServiceManagement \
    -o "$APP/Contents/MacOS/$BIN"

echo "==> Copying icon"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "==> Writing Info.plist"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>HazeClone</string>
    <key>CFBundleDisplayName</key>     <string>HazeClone</string>
    <key>CFBundleExecutable</key>      <string>$BIN</string>
    <key>CFBundleIdentifier</key>      <string>$BUNDLE_ID</string>
    <key>CFBundleIconFile</key>        <string>AppIcon</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>CFBundleVersion</key>         <string>$VERSION</string>
    <key>CFBundleInfoDictionaryVersion</key> <string>6.0</string>
    <key>LSMinimumSystemVersion</key>  <string>11.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSHighResolutionCapable</key> <true/>
</dict>
</plist>
EOF

echo "==> Code-signing (ad-hoc)"
codesign --force --deep --sign - "$APP" 2>/dev/null || \
    echo "   (ad-hoc signing skipped — app will still run locally)"

echo ""
echo "Done: $(pwd)/$APP"
echo "Run with:  open \"$(pwd)/$APP\""
echo "Or from Terminal (to see logs):  \"$(pwd)/$APP/Contents/MacOS/$BIN\""
