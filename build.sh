#!/bin/zsh
# Builds StorageDock.app next to this script.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=StorageDock.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS
cp .build/release/StorageDock $APP/Contents/MacOS/
cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>StorageDock</string>
<key>CFBundleIdentifier</key><string>com.saibapawa.StorageDock</string>
<key>CFBundleExecutable</key><string>StorageDock</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PL
# The hardened runtime stops other programs loading code into the app and borrowing its Full Disk Access.
codesign --force --options runtime --sign - $APP
codesign -dv $APP 2>&1 | grep -q 'flags=.*runtime' || { echo "The hardened runtime isn't on."; exit 1; }
echo "Built $(pwd)/$APP"
