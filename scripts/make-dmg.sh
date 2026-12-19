#!/bin/bash
# Build the RClick2 DMG with a custom drag-to-Applications window.
#
# Usage: bash scripts/make-dmg.sh <app-path> <output-dmg> <background-png>
#
# The Finder layout is best-effort: if Finder automation is unavailable (for
# example on a headless runner), the script still produces a valid compressed
# DMG with the app and /Applications link.

set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "usage: $0 <app-path> <output-dmg> <background-png>" >&2
  exit 2
fi

APP_PATH="$1"
OUTPUT_DMG="$2"
BACKGROUND_PNG="$3"
VOLUME_NAME="RClick2"

if [ ! -d "$APP_PATH" ]; then
  echo "Error: app bundle not found: $APP_PATH" >&2
  exit 1
fi
if [ ! -f "$BACKGROUND_PNG" ]; then
  echo "Error: DMG background not found: $BACKGROUND_PNG" >&2
  exit 1
fi

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/rclick2-dmg.XXXXXX")
STAGING_DIR="$WORK_DIR/staging"
MOUNT_DIR=""
RW_DMG="$WORK_DIR/RClick2-rw.dmg"
MOUNTED=0

cleanup() {
  if [ "$MOUNTED" -eq 1 ] && [ -n "$MOUNT_DIR" ]; then
    hdiutil detach "$MOUNT_DIR" -force -quiet >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

mkdir -p "$STAGING_DIR/.background" "$(dirname "$OUTPUT_DMG")"
ditto "$APP_PATH" "$STAGING_DIR/RClick2.app"
ln -s /Applications "$STAGING_DIR/Applications"
cp "$BACKGROUND_PNG" "$STAGING_DIR/.background/background.png"
BACKGROUND_2X="${BACKGROUND_PNG%.png}@2x.png"
if [ -f "$BACKGROUND_2X" ]; then
  cp "$BACKGROUND_2X" "$STAGING_DIR/.background/background@2x.png"
fi

hdiutil create \
  -fs HFS+ \
  -srcfolder "$STAGING_DIR" \
  -volname "$VOLUME_NAME" \
  -format UDRW \
  -ov \
  "$RW_DMG" >/dev/null

# Let macOS mount under /Volumes so Finder can see the volume as a disk.
# (A custom -mountpoint outside /Volumes is not visible to Finder.)
ATTACH_OUTPUT=$(hdiutil attach "$RW_DMG" -readwrite -noverify -noautoopen)
MOUNT_DIR=$(printf '%s\n' "$ATTACH_OUTPUT" | sed -n 's#.*\(/Volumes/.*\)#\1#p' | head -n 1)
if [ -z "$MOUNT_DIR" ]; then
  echo "Error: could not determine mounted DMG path" >&2
  printf '%s\n' "$ATTACH_OUTPUT" >&2
  exit 1
fi
MOUNTED=1
ACTUAL_VOLUME_NAME=$(basename "$MOUNT_DIR")

# Launch/open the volume so Finder registers it even on a fresh runner session.
open "$MOUNT_DIR" >/dev/null 2>&1 || true
sleep 2

# Arrange the Finder window: icon view, background artwork, app and
# Applications positions. Keep this block best-effort so a Finder automation
# failure never blocks publishing a usable DMG.
if osascript - "$ACTUAL_VOLUME_NAME" <<'APPLESCRIPT'
on run argv
    set volumeName to item 1 of argv
    tell application "Finder"
        set targetDisk to disk volumeName
        tell targetDisk
            open
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set the bounds of container window to {200, 120, 860, 570}
            set viewOptions to the icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 112
            set text size of viewOptions to 14
            set background picture of viewOptions to file ".background:background.png"
            set position of item "RClick2.app" of container window to {168, 230}
            set position of item "Applications" of container window to {492, 230}
            update without registering applications
            delay 1
            close
        end tell
    end tell
end run
APPLESCRIPT
then
  echo "Styled DMG window created"
else
  echo "Warning: Finder layout automation failed; keeping default icon layout" >&2
  osascript -e 'tell application "Finder" to get name of every disk' >&2 || true
fi

sync
if ! hdiutil detach "$MOUNT_DIR" -quiet; then
  sleep 2
  hdiutil detach "$MOUNT_DIR" -force -quiet
fi
MOUNTED=0

if [[ "$OUTPUT_DMG" == *.dmg ]]; then
  OUTPUT_BASE="${OUTPUT_DMG%.dmg}"
else
  OUTPUT_BASE="$OUTPUT_DMG"
fi
rm -f "$OUTPUT_DMG" "${OUTPUT_BASE}.dmg"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$OUTPUT_BASE" >/dev/null
if [ ! -f "$OUTPUT_DMG" ]; then
  echo "Error: DMG was not created at $OUTPUT_DMG" >&2
  exit 1
fi
echo "Created $OUTPUT_DMG"
