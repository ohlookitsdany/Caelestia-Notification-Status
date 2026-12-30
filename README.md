# Caelestia notification button

A bell for the status icons in the [Caelestia](https://github.com/caelestia-dots/shell) bar, next to the speaker, network and Bluetooth icons.

- **Left click:** toggle the notification panel (the sidebar), so you don't have to drag in from the right edge.
- **Right click:** toggle Do Not Disturb. 
- **Do Not Disturb on:** the bell turns into a slashed bell.
- **Notifications waiting in the panel:** a small dot appears on the bell, and goes away when the panel is empty.
- No hover popout.

It follows the same Do Not Disturb setting as the Toggles panel and the keyboard shortcut, so the icon always matches.

## Requirements

- Caelestia shell **2.7 or newer** (uses `PersistentState.doNotDisturb`).
- `python3`, `patch` and `diff` (already on most systems).

## Install

```
git clone https://github.com/ohlookitsdany/Caelestia-Notification-Status.git
cd Caelestia-Notification-Status
./install.sh
caelestia shell restart -d
```

Do not use `sudo`. The installer refuses to run as root, because it only changes files in your home folder.

The installer picks one of two ways to apply the change:

1. **Patch overlay** (if you have `~/.config/caelestia/shell-overlay/build.sh`): it adds a patch under `shell-overlay/patches/` and runs a rebuild. Package updates keep working.
2. **User copy** (a real, full copy of the shell at `~/.config/quickshell/caelestia`): it edits `StatusIcons.qml` in place and keeps a `.bak-notifbutton` backup next to it. A copy does not receive shell updates by itself, so re-copy and re-run the installer after you update.

If `~/.config/quickshell/caelestia` is a set of symlinks into `/etc` and you have no overlay, the installer stops and tells you why.

## Config

The bell is an entry (`"id": "notifications"`) in `bar.statusIcons`. The installer adds it to `~/.config/caelestia/shell.json` and to any per-monitor `monitors/*/shell.json` that defines its own `bar.statusIcons` list. Backups are saved next to each file as `.bak-notifbutton`.

If your `shell.json` has no `bar.statusIcons` list yet, the installer prints what to add instead of guessing your defaults. A custom list replaces the defaults, so include every icon you want to keep.

To hide the bell on one monitor, set its entry to `"enabled": false` in that monitor's file.

Use `--no-config` to install the code and leave your config files alone.

## Uninstall

```
./install.sh --uninstall
caelestia shell restart -d
```

## Notes

- The left click runs `qs -c caelestia ipc call drawers toggle sidebar`. If your shell config isn't named `caelestia`, change the name in `install.sh` before installing.
- Running the installer again is safe: it does nothing if the button is current, and it upgrades an older version in place. If you edited the button by hand, it leaves your edit alone and says so.
- The dot uses your theme's primary colour. To change it, edit the `color:` line of the `Rectangle` in the button's entry in `StatusIcons.qml` (for example `Colours.palette.error`).
