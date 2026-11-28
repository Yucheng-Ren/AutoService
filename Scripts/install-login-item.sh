#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.toolserv.app"
LEGACY_LABEL="com.toolsev.app"
DOMAIN="gui/$(id -u)"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LEGACY_PLIST="$HOME/Library/LaunchAgents/$LEGACY_LABEL.plist"
APP_PATH="${1:-/Applications/Auto Service.app}"

if [[ ! -d "$APP_PATH" && -d "$ROOT/dist/Auto Service.app" ]]; then
  APP_PATH="$ROOT/dist/Auto Service.app"
fi

if [[ ! -x "$APP_PATH/Contents/MacOS/AutoService" ]]; then
  echo "Auto Service.app was not found at $APP_PATH"
  echo "Build the DMG with Scripts/build-dmg.sh, install Auto Service.app, then run this script again."
  exit 1
fi

APP_PATH="$(cd "$(dirname "$APP_PATH")" && pwd)/$(basename "$APP_PATH")"

mkdir -p "$HOME/Library/LaunchAgents"

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string>
    <string>-gj</string>
    <string>$APP_PATH</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>StandardOutPath</key>
  <string>$HOME/.toolserv/toolserv.out.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/.toolserv/toolserv.err.log</string>
</dict>
</plist>
PLIST

mkdir -p "$HOME/.toolserv"
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootout "$DOMAIN/$LEGACY_LABEL" 2>/dev/null || true
rm -f "$LEGACY_PLIST"
launchctl bootstrap "$DOMAIN" "$PLIST"
launchctl kickstart -k "$DOMAIN/$LABEL"

echo "Installed Auto Service login item for $APP_PATH"
