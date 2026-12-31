# App Watchdog 1.0.0

The first release of the menu bar app for App Watchdog. The background agent still does the
watching; the app shows what it is doing and lets you change it.

## New

- **See pauses at a glance.** The menu bar icon changes when everything, or just one app, is
  paused. The panel shows how long each pause has lasted.
- **Pause and resume** one app or all of them. Resuming one app while everything is paused
  brings back only that app.
- **Daily reminder** while anything is paused, starting a day after the pause, with a button
  to resume. The app has to be open and allowed to send notifications.
- **Add and remove watched apps** in Settings.
- **Check Now** runs a check without waiting for the next one.
- **Dock icon** (off by default) and **Open at login**.

## Install

Open the disk image and drag AppWatchdog to Applications. If the background agent isn't
installed, press Start in the menu. Allow notifications when asked, and turn on Open at login
in Settings to keep the reminders coming.

Requires macOS 14 or later. Universal: Apple silicon and Intel.

## Good to know

- Quitting the menu bar app doesn't stop the watchdog.
- Overdue checks are edited in `watchdog.conf`. The README describes the format.
- `app-watchdog.sh resume <bundle id>` still has no effect while `pause all` is on. Use
  `resume all`, or resume the app from the menu.
