#!/bin/zsh
# Package build/Yunzii for Mac.app into build/Yunzii-for-Mac.dmg (drag-to-Applications disk image).
# Run ./build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/Yunzii for Mac.app"
DMG="build/Yunzii-for-Mac.dmg"
STAGE="build/dmg"
[[ -d "$APP" ]] || { echo "Missing $APP, run ./build.sh first" >&2; exit 1; }

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Yunzii for Mac" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
echo "DMG: $PWD/$DMG"
