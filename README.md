# App Watchdog

A per-user LaunchAgent that keeps background Mac apps running and warns when the work
they should be doing goes stale.

It exists because a menu bar backup app with launch-at-login (`SMAppService.mainApp`)
quit one morning and stayed down for several days. Ooops! A login item starts the app at login
and nothing more. If the app quits, nothing reopens it until the next login. Its
schedule ran on in-app timers, so every backup run was missed and nothing reported it.

## What it does

Every 5 minutes, and once at load:

1. **Reopens apps that should be running.** It checks with `lsappinfo` and reopens with
   `open -g -b <bundle id>`: in the background, through Launch Services, so it can't
   start a second copy. Each reopen is logged and posts a notification.
2. **Checks freshness.** For each source (the newest matching log file, or a date stored
   in an app's preferences) it warns when the last activity is older than its limit.
   This also catches an app that is running but has stopped doing its work.
   - An item has to stay stale for 15 minutes before it alerts. That gives an app time
     to catch up on missed runs after wake or after being reopened.
   - It repeats the same alert at most every 6 hours, and logs when the item is fresh again.

## Install

```bash
./install.sh
```

This copies `app-watchdog.sh` to `~/Library/Application Support/AppWatchdog/`. It also
creates `watchdog.conf` there from the example, but only if you don't already have one.
Then it writes `~/Library/LaunchAgents/local.app-watchdog.plist` and loads it. Run it
again after you change the script. Remove the agent with `./uninstall.sh`, which keeps
your config and log.

## Menu bar app

`MenuBarApp/` is an optional SwiftUI app (macOS 14 or later) for the same watchdog. The
agent still does the watching, so quitting the app stops nothing except its reminders.

- See which apps are running, not running or paused, and pause or resume them.
- Get a daily reminder while anything is paused, with a button to resume.
- Add or remove watched apps in Settings. Overdue checks are still edited in `watchdog.conf`.
- Show a Dock icon as well, if you want one. Turn on Open at login to keep the reminders coming.

It uses the same config, pause files and log as the script, so a pause made in Terminal
shows up in the app and the other way round.

Download it from [Releases](https://github.com/macvfx/AppWatchdog/releases). If the agent
isn't installed yet, the app's **Start** button installs it. To build the app yourself, open
`MenuBarApp/AppWatchdog.xcodeproj` in Xcode, or run:

```bash
xcodebuild -project MenuBarApp/AppWatchdog.xcodeproj -scheme AppWatchdog -configuration Release
```

After changing `MenuBarApp/project.yml`, run `xcodegen generate` in that folder.

## Config

`~/Library/Application Support/AppWatchdog/watchdog.conf`: tab-separated, `#` for comments.

```
app   <bundle id>  <label>  [app path]
log   <bundle id>  <label>  <directory>  <file glob>  <max age, minutes>
pref  <bundle id>  <label>  <defaults domain>  <date key>  <max age, minutes>
```

- Give an `app` line its path (for example `/Applications/Foo.app`) if you ever run test
  builds of the same app. Without it, `open -b` reopens whichever copy Launch Services
  picks, which after a test session can be the Debug build in DerivedData.
- `log` uses the modification time of the newest file matching the glob.
- `pref` reads a date written by `UserDefaults`, such as `2026-01-01 09:00:00 +0000`.
- Set limits to the interval plus room for one missed run. For example, use 180 for an
  hourly job and 1800 for a daily one, which allows for nights the Mac was asleep.
- **Don't point a source at `~/Desktop`, `~/Documents` or `~/Downloads`.** The agent runs
  `/bin/bash`, and privacy protection blocks it from those folders. Use a log under
  `~/Library` or a `pref` entry instead.

Config changes take effect on the next pass. You don't need to reload anything.

## Everyday commands

```bash
W="$HOME/Library/Application Support/AppWatchdog/app-watchdog.sh"
"$W" status                       # every check and its state
"$W" --dry-run                    # what a pass would do, changing nothing
"$W" pause com.example.BackupApp  # quitting it on purpose: stop reopening and alerting
"$W" resume com.example.BackupApp
"$W" pause all                    # everything, e.g. while testing builds
```

`pause all` wins over everything: while it is on, `resume <bundle id>` changes nothing. Use
`resume all`, or resume the one app from the menu bar app.

If you quit a watched app without pausing it first, it is reopened within 5 minutes.

## Files

| Path | What |
|---|---|
| `~/Library/Application Support/AppWatchdog/watchdog.conf` | your checks |
| `~/Library/Application Support/AppWatchdog/state/` | pause markers, stale bookkeeping |
| `~/Library/Logs/AppWatchdog.log` | reopens, stale/fresh changes, alerts (trimmed at 1 MB) |
| `~/Library/LaunchAgents/local.app-watchdog.plist` | the agent (from the template) |

## Limits

- It runs only while you are logged in to the desktop (`LimitLoadToSessionType Aqua`).
  It does nothing during sleep or at the login window.
- It reopens an app that quit for any reason, including a deliberate Quit. Use `pause`.
- Notifications come from `osascript`, so macOS may attribute them to Script Editor
  and may ask once to allow them.
- It doesn't replace a fix in each app. Those apps should still restart themselves after
  a crash, log when they quit, and refuse to run a second copy.

## License

MIT. See `LICENSE`.
