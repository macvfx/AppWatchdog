#!/bin/bash
# Installs App Watchdog for the current user and starts its LaunchAgent.
# Re-run after editing app-watchdog.sh; an existing watchdog.conf is never overwritten.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BASE="$HOME/Library/Application Support/AppWatchdog"
AGENT="$HOME/Library/LaunchAgents/local.app-watchdog.plist"
LABEL="local.app-watchdog"

mkdir -p "$BASE" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
install -m 755 "$HERE/app-watchdog.sh" "$BASE/app-watchdog.sh"
if [ ! -f "$BASE/watchdog.conf" ]; then
    install -m 644 "$HERE/watchdog.conf.example" "$BASE/watchdog.conf"
    echo "Created $BASE/watchdog.conf from the example: edit it, then run install.sh again."
fi

sed -e "s|__SCRIPT__|$BASE/app-watchdog.sh|" \
    -e "s|__ERRLOG__|$HOME/Library/Logs/AppWatchdog.stderr.log|" \
    "$HERE/local.app-watchdog.plist.template" > "$AGENT"
plutil -lint "$AGENT" >/dev/null

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"
echo "Loaded $LABEL (every 5 minutes). Check it with:"
echo "  \"$BASE/app-watchdog.sh\" status"
