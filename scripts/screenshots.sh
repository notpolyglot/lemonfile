#!/usr/bin/env bash
# Regenerates the README screenshots in docs/screenshots/.
#
# Creates a throwaway "~/LemonFile Demo" folder with sample files, runs a
# debug build in screenshot mode (see Sources/LemonFile/DemoMode.swift), and
# captures ONLY the app window with `screencapture -l <window id>` (no desktop,
# no other apps). Then deletes the demo folder. Your real bookmarks, drive
# names and settings never appear or change.
#
# Needs Screen Recording permission for your terminal
# (System Settings → Privacy & Security → Screen Recording).
#
#   scripts/screenshots.sh          # dark + light
set -euo pipefail
cd "$(dirname "$0")/.."

DEMO="$HOME/LemonFile Demo"
OUT="docs/screenshots"
if [ -e "$DEMO" ]; then
  echo "Refusing to run: $DEMO already exists." >&2
  exit 1
fi
cleanup() { rm -rf "$DEMO"; }
trap cleanup EXIT

mkdir -p "$DEMO"/{Projects,Photos,Notes,Music} "$DEMO/Projects/lemonfile" "$OUT"
swift scripts/make-demo-images.swift "$DEMO"
cp "$DEMO"/*.jpg "$DEMO/Photos/"
printf '# Trip plan\n\n- Menton lemon festival\n- Train along the coast\n' > "$DEMO/README.md"
printf 'buy lemons\ncall about the apartment\n' > "$DEMO/todo.txt"
printf 'item,cost\nfood,120\ntrain,45\n' > "$DEMO/budget.csv"
printf 'print("hello from LemonFile")\n' > "$DEMO/hello.swift"
printf '<!doctype html><title>Lemon</title><h1>Lemon</h1>\n' > "$DEMO/index.html"
printf '{"name": "lemon", "version": 1}\n' > "$DEMO/config.json"
printf 'notes\n' > "$DEMO/Notes/ideas.md"

swift build
BIN="$(swift build --show-bin-path)/LemonFile"
for appearance in dark light; do
  LEMONFILE_SCREENSHOTS="$OUT" LEMONFILE_DEMO_DIR="$DEMO" LEMONFILE_APPEARANCE="$appearance" "$BIN" &
  APP_PID=$!
  # The app writes $OUT/.ready ("<name> <window id>") when a view is ready.
  while kill -0 "$APP_PID" 2>/dev/null; do
    if [ -f "$OUT/.ready" ]; then
      read -r NAME WID < "$OUT/.ready"
      screencapture -x -l "$WID" "$OUT/$NAME.png"
      echo "captured $NAME"
      rm -f "$OUT/.ready"
    fi
    sleep 0.1
  done
done
rm -f "$OUT/.ready"
ls -la "$OUT"
