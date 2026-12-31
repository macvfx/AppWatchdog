# App Watchdog User Guide

For the menu bar app, version 1.0.0. It needs macOS 14 or later. For the script and the config
format, see the [README](README.md).

App Watchdog keeps chosen apps running. If one quits, it is reopened within 5 minutes. When you
want an app to stay closed, for example while you test a new build, you pause it.

There are two parts:

- **The background agent** does the watching. It starts when you log in and has no window.
- **The menu bar app** shows what the agent is doing and lets you change it. You can quit it
  and the watching carries on. Only the daily reminders stop.

## Set up

1. Download the disk image from [Releases](https://github.com/macvfx/AppWatchdog/releases),
   open it, and drag **AppWatchdog** to Applications.
2. Open it. An icon appears in the menu bar. When macOS asks about notifications, choose Allow:
   the daily reminder needs them.
3. Click the icon. If the panel says **The watchdog isn't running**, press **Start**. This
   installs the background agent for your user account.
4. Open **Settings**, press **Add App…** and choose the apps to keep running.
5. Turn on **Open at login** so the icon and the reminders come back after a restart.

If you already use the script, there is nothing to set up. The app picks up your existing
config and pauses.

## The menu bar icon

| Icon | Meaning |
|---|---|
| Dog, filled | Everything is being watched |
| Dog, outlined | No apps have been added yet |
| Pause sign, filled | Everything is paused |
| Pause sign, outlined | At least one app is paused |
| Triangle | Needs a look: an app isn't running, a check is overdue, the agent isn't loaded, or the config can't be read |

The triangle takes priority over the outlined pause sign.

## Pause and resume

- **Pause** next to an app stops it being reopened and silences its overdue alerts. It doesn't
  quit the app.
- **Resume** starts watching it again.
- **Pause All** and **Resume All** do the same for every app. Resume All also clears apps you
  paused one by one.
- If everything is paused and you resume one app, only that one is watched again. The others
  stay paused.

A pause lasts until you resume, even after a restart. The panel shows when it began.

**To quit a watched app on purpose:** pause it first, then quit it. Otherwise it comes back
within 5 minutes.

## The daily reminder

If anything has been paused for a day, you get a notification, then one a day until you resume.
Short pauses never trigger it. The notification has a **Resume** button, or **Resume All** if
more than one app is paused.

The menu bar app has to be open. To turn reminders off, use **Remind me daily while anything is
paused** in Settings.

## Check Now

The agent checks every 5 minutes. **Check Now** runs a check straight away, which is handy after
you resume an app that isn't running. It is unavailable while everything is paused.

## Add and remove apps

**Add App…** watches the copy you choose, where it is now. If you move the app later, remove it
and add it again.

The trash button stops watching an app and removes its overdue checks too. The previous config is
kept as `watchdog.conf.bak`, in the same folder as `watchdog.conf`.

## Overdue checks

A check warns when an app's work, such as a backup, hasn't happened for too long, even if the app
is running. The app shows these checks, but you add and change them in the config file: press
**Edit Config File** in Settings. The [README](README.md#config) describes the format.

## Dock icon

**Show icon in the Dock** in Settings adds a Dock icon beside the menu bar one. Clicking it opens
Settings.

## Update

The app doesn't check for updates. Download the new version from
[Releases](https://github.com/macvfx/AppWatchdog/releases), quit the menu bar app, and replace
the copy in Applications.

This doesn't change an agent you already have. If release notes say the script changed, download
the repository and run `./install.sh` as well. Your config is kept.

## Uninstall

1. Quit the menu bar app and move it to the Trash. If you turned on Open at login, turn it off
   first.
2. Stop and remove the agent in Terminal:

```bash
launchctl bootout "gui/$(id -u)/local.app-watchdog"; rm ~/Library/LaunchAgents/local.app-watchdog.plist
```

Your config stays in `~/Library/Application Support/AppWatchdog/`, and the log is
`~/Library/Logs/AppWatchdog.log`. Delete them if you don't want them.

## If something isn't right

| What you see | What to do |
|---|---|
| An app keeps coming back after you quit it | It is being watched. Pause it, then quit it. |
| An app isn't reopened | Check that it isn't paused, then press Check Now. If it still doesn't open, look in **Log**. |
| **The watchdog isn't running** | Press **Start**. |
| `resume` in Terminal has no effect | Everything is paused, and that wins. Use Resume All, or resume the app from the menu. |
| No daily reminder | Allow notifications for App Watchdog in System Settings › Notifications, and keep the app open. |
| Notifications from Script Editor | Those come from the background agent. macOS may name Script Editor as the sender. |
