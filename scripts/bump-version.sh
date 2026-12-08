#!/usr/bin/env bash
# Bumps the app version in Resources/Info.plist. Pushing the change to main
# makes GitHub Actions publish a release (see docs/releasing.md).
#
#   scripts/bump-version.sh patch    # 1.2.3 → 1.2.4   bug fixes
#   scripts/bump-version.sh minor    # 1.2.3 → 1.3.0   new features
#   scripts/bump-version.sh major    # 1.2.3 → 2.0.0   big changes / breaking
#   scripts/bump-version.sh 1.5.0    # set an exact version
#
# Also increments CFBundleVersion (the build number) by 1 every time.
set -euo pipefail
cd "$(dirname "$0")/.."

PLIST=Resources/Info.plist
CURRENT=$(plutil -extract CFBundleShortVersionString raw "$PLIST")
BUILD=$(plutil -extract CFBundleVersion raw "$PLIST")

IFS=. read -r MAJOR MINOR PATCH <<< "$CURRENT"
MINOR=${MINOR:-0}; PATCH=${PATCH:-0}

case "${1:-}" in
  patch) PATCH=$((PATCH + 1)) ;;
  minor) MINOR=$((MINOR + 1)); PATCH=0 ;;
  major) MAJOR=$((MAJOR + 1)); MINOR=0; PATCH=0 ;;
  [0-9]*)
    IFS=. read -r MAJOR MINOR PATCH <<< "$1"
    MINOR=${MINOR:-0}; PATCH=${PATCH:-0} ;;
  *)
    echo "usage: $0 patch|minor|major|<x.y.z>   (current: $CURRENT, build $BUILD)" >&2
    exit 1 ;;
esac

NEW="$MAJOR.$MINOR.$PATCH"
NEW_BUILD=$((BUILD + 1))

# Versions only go up (compare as x.y.z, so "1.0" == "1.0.0").
IFS=. read -r CMA CMI CPA <<< "$CURRENT"
CURRENT_FULL="$CMA.${CMI:-0}.${CPA:-0}"
HIGHEST=$(printf '%s\n%s\n' "$CURRENT_FULL" "$NEW" | sort -V | tail -1)
if [ "$NEW" = "$CURRENT_FULL" ] || [ "$HIGHEST" != "$NEW" ]; then
  echo "v$NEW isn't higher than the current version ($CURRENT)." >&2
  exit 1
fi

if git rev-parse -q --verify "refs/tags/v$NEW" >/dev/null || \
   git ls-remote --exit-code --tags origin "v$NEW" >/dev/null 2>&1; then
  echo "v$NEW already exists. Pick a higher version." >&2
  exit 1
fi

plutil -replace CFBundleShortVersionString -string "$NEW" "$PLIST"
plutil -replace CFBundleVersion -string "$NEW_BUILD" "$PLIST"

echo "Version $CURRENT → $NEW (build $NEW_BUILD)"
echo
echo "To publish the release:"
echo "  git commit -am \"Release v$NEW\" && git push"
