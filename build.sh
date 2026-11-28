#!/bin/zsh
# Build "AL80 Screen.app" (universal, ad-hoc signed) into ./build
set -euo pipefail
cd "$(dirname "$0")"
APP="build/AL80 Screen.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library \
    -target $arch-apple-macos13.0 \
    -o build/AL80Screen-$arch Sources/*.swift
done
lipo -create build/AL80Screen-arm64 build/AL80Screen-x86_64 -output "$APP/Contents/MacOS/AL80Screen"
rm build/AL80Screen-*

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AL80 Screen</string>
  <key>CFBundleDisplayName</key><string>AL80 Screen</string>
  <key>CFBundleIdentifier</key><string>local.al80screen</string>
  <key>CFBundleExecutable</key><string>AL80Screen</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built: $PWD/$APP"
