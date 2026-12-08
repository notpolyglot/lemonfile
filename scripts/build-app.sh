#!/usr/bin/env bash
# Builds LemonFile.app into ./build (release, ad-hoc signed).
#   scripts/build-app.sh            # build only
#   scripts/build-app.sh --install  # also copy to ~/Applications
#   scripts/build-app.sh --run      # build and launch
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/LemonFile.app
swift build -c release
BIN="$(swift build -c release --show-bin-path)/LemonFile"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LemonFile"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# App icon (generated once, then cached in build/)
if [ ! -f build/AppIcon.icns ]; then
  ICONSET="$(swift scripts/make-icon.swift build)"
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

for arg in "$@"; do
  case "$arg" in
    --install)
      mkdir -p ~/Applications
      rm -rf ~/Applications/LemonFile.app
      cp -R "$APP" ~/Applications/
      echo "Installed to ~/Applications/LemonFile.app" ;;
    --run)
      open "$APP" ;;
  esac
done
