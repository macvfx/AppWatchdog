#!/bin/bash
# Stops and removes the App Watchdog LaunchAgent. Keeps the config, state and log.
set -u
launchctl bootout "gui/$(id -u)/local.app-watchdog" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/local.app-watchdog.plist"
echo "App Watchdog agent removed. Config and log left in place:"
echo "  $HOME/Library/Application Support/AppWatchdog/"
echo "  $HOME/Library/Logs/AppWatchdog.log"
