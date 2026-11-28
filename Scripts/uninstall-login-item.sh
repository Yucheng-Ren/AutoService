#!/bin/zsh
set -euo pipefail

LABEL="com.toolserv.app"
LEGACY_LABEL="com.toolsev.app"
DOMAIN="gui/$(id -u)"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LEGACY_PLIST="$HOME/Library/LaunchAgents/$LEGACY_LABEL.plist"

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootout "$DOMAIN/$LEGACY_LABEL" 2>/dev/null || true
rm -f "$PLIST"
rm -f "$LEGACY_PLIST"

echo "Removed Auto Service login item: $PLIST"
