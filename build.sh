#!/bin/zsh
# Build "Yunzii for Mac.app" (universal, ad-hoc signed) into ./build
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Yunzii for Mac.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library \
    -target $arch-apple-macos13.0 \
    -o build/YunziiMac-$arch Sources/*.swift
done
lipo -create build/YunziiMac-arm64 build/YunziiMac-x86_64 -output "$APP/Contents/MacOS/YunziiMac"
rm build/YunziiMac-*

swift tools/make-icon.swift build/AppIcon.iconset >/dev/null
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset
cp -R Resources/*.lproj "$APP/Contents/Resources/"

VERSION="${VERSION:-1.0}"   # release builds pass VERSION from the git tag
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
YEAR=$(date +%Y)

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Yunzii for Mac</string>
  <key>CFBundleDisplayName</key><string>Yunzii for Mac</string>
  <key>CFBundleIdentifier</key><string>local.al80screen</string>
  <key>CFBundleExecutable</key><string>YunziiMac</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>vi</string>
  <key>CFBundleLocalizations</key><array><string>vi</string><string>en</string><string>zh-Hans</string><string>ja</string><string>ko</string></array>
  <key>NSHumanReadableCopyright</key><string>© $YEAR — LCD screen, RGB lighting and keymap for YUNZII keyboards</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built: $PWD/$APP"
