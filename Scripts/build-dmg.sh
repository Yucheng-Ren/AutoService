#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Auto Service"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/$APP_NAME.dmg"
VOLUME_ICON="$APP/Contents/Resources/$APP_NAME.icns"
RW_DMG="$DIST/$APP_NAME-rw.dmg"
MOUNT_POINT="$(mktemp -d)"
MOUNTED=0

cleanup() {
  if [[ "$MOUNTED" == "1" ]]; then
    hdiutil detach "$MOUNT_POINT" >/dev/null 2>&1 || true
  fi

  rm -rf "$MOUNT_POINT"
  rm -f "$RW_DMG"
}
trap cleanup EXIT

"$ROOT/Scripts/build-app.sh"

rm -f "$DMG" "$RW_DMG"

hdiutil create \
  -volname "$APP_NAME" \
  -size 32m \
  -fs HFS+ \
  -ov \
  "$RW_DMG" >/dev/null

hdiutil attach \
  -nobrowse \
  -mountpoint "$MOUNT_POINT" \
  "$RW_DMG" >/dev/null
MOUNTED=1

cp -R "$APP" "$MOUNT_POINT/$APP_NAME.app"
ln -s /Applications "$MOUNT_POINT/Applications"

if [[ -f "$VOLUME_ICON" ]]; then
  cp "$VOLUME_ICON" "$MOUNT_POINT/.VolumeIcon.icns"

  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a V "$MOUNT_POINT/.VolumeIcon.icns"
    SetFile -a C "$MOUNT_POINT"
  else
    echo "SetFile was not found; DMG volume icon metadata was not set."
  fi
fi

sync
hdiutil detach "$MOUNT_POINT" >/dev/null
MOUNTED=0

hdiutil convert \
  "$RW_DMG" \
  -format UDZO \
  -o "$DMG" >/dev/null

if [[ -f "$VOLUME_ICON" ]]; then
  VERIFY_MOUNT="$(mktemp -d)"
  hdiutil attach \
    -nobrowse \
    -readonly \
    -mountpoint "$VERIFY_MOUNT" \
    "$DMG" >/dev/null

  if [[ ! -f "$VERIFY_MOUNT/.VolumeIcon.icns" ]]; then
    hdiutil detach "$VERIFY_MOUNT" >/dev/null
    rm -rf "$VERIFY_MOUNT"
    echo "DMG was created, but .VolumeIcon.icns was not preserved."
    exit 1
  fi

  hdiutil detach "$VERIFY_MOUNT" >/dev/null
  rm -rf "$VERIFY_MOUNT"
fi

echo "Built $DMG"
