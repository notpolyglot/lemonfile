#!/usr/bin/env bash
# Builds LemonFile.app into ./build (release, ad-hoc signed).
#   scripts/build-app.sh            # build only
#   scripts/build-app.sh --install  # also copy to ~/Applications
#   scripts/build-app.sh --run      # build and launch
#   scripts/build-app.sh --dmg      # also make build/LemonFile.dmg (drag-to-Applications installer)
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

# Keep builds free of metadata: drop local symbol names and any extended
# attributes (provenance, quarantine, Finder info), then sign ad hoc
# (no identity, no team ID).
strip -x "$APP/Contents/MacOS/LemonFile"
xattr -cr "$APP"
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
    --dmg)
      # Installer disk image: LemonFile.app + an Applications shortcut.
      # The app is staged without resource forks/xattrs/quarantine so the
      # image carries no extra metadata.
      STAGE=build/dmg
      rm -rf "$STAGE" build/LemonFile.dmg
      mkdir -p "$STAGE"
      ditto --norsrc --noextattr --noqtn "$APP" "$STAGE/LemonFile.app"
      ln -s /Applications "$STAGE/Applications"
      xattr -cr "$STAGE" 2>/dev/null || true
      hdiutil create -quiet -volname "LemonFile" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/LemonFile.dmg
      rm -rf "$STAGE"
      echo "Packaged build/LemonFile.dmg" ;;
  esac
done
