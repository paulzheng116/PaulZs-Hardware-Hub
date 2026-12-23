#!/bin/bash
# 编译并打包成 build/Hardware Hub.app；加 --install 则装到 /Applications 并打开。
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP="build/Hardware Hub.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/HardwareHub "$APP/Contents/MacOS/HardwareHub"

if [ ! -f build/AppIcon.icns ]; then
    swift tools/make_icon.swift build/AppIcon.iconset
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Hardware Hub</string>
    <key>CFBundleDisplayName</key><string>Hardware Hub</string>
    <key>CFBundleIdentifier</key><string>com.paulz.hardware-hub</string>
    <key>CFBundleExecutable</key><string>HardwareHub</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppTransportSecurity</key>
    <dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"
echo "built: $APP"

if [ "${1:-}" = "--install" ]; then
    osascript -e 'tell application id "com.paulz.hardware-hub" to quit' 2>/dev/null || true
    rm -rf "/Applications/Hardware Hub.app"
    cp -R "$APP" "/Applications/Hardware Hub.app"
    open "/Applications/Hardware Hub.app"
    echo "installed: /Applications/Hardware Hub.app"
fi
