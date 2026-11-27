#!/usr/bin/env bash
# 生成 dist/Ejector.app（菜单栏常驻，LSUIElement）。
set -euo pipefail

cd "$(dirname "$0")/.."

APP="dist/Ejector.app"

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp ".build/release/Ejector" "$APP/Contents/MacOS/Ejector"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Ejector</string>
    <key>CFBundleIdentifier</key>
    <string>com.zihanwang.ejector</string>
    <key>CFBundleName</key>
    <string>Ejector</string>
    <key>CFBundleDisplayName</key>
    <string>Ejector</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "built $APP"
