# Changelog

## Documentation, after 1.0.0

- Added `USER-GUIDE.md` for the menu bar app.
- The README now introduces the app first, with install and update steps for the app and for
  the script. Before, it was organised around the script and mentioned the app partway down.

## Menu bar app 1.0.0 (build 1)

### Features
- **App Watchdog menu bar app** (`MenuBarApp/`). Shows each watched app as running, not
  running or paused, and pauses or resumes one app or all of them.
- **The menu bar icon shows a pause.** It is filled when everything is paused and outlined when
  at least one app is. The panel says when the pause started. Before, a forgotten `pause all`
  left everything unwatched with nothing on screen to say so.
- **Daily reminder while anything is paused**, starting a day after the pause, with a button
  that resumes. It can be turned off in Settings.
- **Add and remove watched apps** in Settings. Comments and other lines in `watchdog.conf` are
  kept, and the previous version is saved as `watchdog.conf.bak`.
- **Resuming one app while everything is paused works.** The app lifts `all` and pauses the
  others one by one. In the script, `resume <bundle id>` still has no effect until
  `resume all`, because the `all` marker wins.
- **Check Now** runs a pass at once, and **Start** installs or loads the agent if it isn't loaded.
- **Optional Dock icon**, off by default, and **Open at login**.
