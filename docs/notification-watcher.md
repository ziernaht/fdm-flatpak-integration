# Notification watcher (optional)

FDM can request a very long display time for its notifications (109 seconds was
observed for "Download added"). This optional systemd user service closes
notifications sent under the app name `Free Download Manager` 5 seconds after
they appear. This includes FDM error notifications. If a notification is
replaced (same ID), the 5 seconds restart from the replacement.

It is separate from `install.sh`, which neither installs nor removes it.

## Requirements

- `/usr/bin/python3` with PyGObject (`gi`)
- A systemd user session and a D-Bus session bus that allows `BecomeMonitor`

## Install

Run from the repository root. This overwrites files of the same name.

```sh
install -D -m 755 notification-watcher/fdm-notify-close ~/.local/bin/fdm-notify-close
install -D -m 644 notification-watcher/fdm-notify-close.service ~/.config/systemd/user/fdm-notify-close.service
systemctl --user daemon-reload
systemctl --user enable --now fdm-notify-close.service
```

To update an existing installation, run the same commands, then
`systemctl --user restart fdm-notify-close.service`.

## Change the delay

Set `FDM_NOTIFY_CLOSE_DELAY_MS` (100–600000 milliseconds). Invalid values are
logged and the default of 5000 is used. With systemd:

```sh
systemctl --user edit fdm-notify-close.service
```

and add:

```ini
[Service]
Environment=FDM_NOTIFY_CLOSE_DELAY_MS=10000
```

## Check

```sh
systemctl --user status fdm-notify-close.service
notify-send -t 60000 -a "Free Download Manager" "Watcher test" "Closes after 5 seconds"
```

If the watcher keeps failing (for example because the bus refuses
`BecomeMonitor`), systemd stops restarting it after 5 attempts within
2 minutes instead of retrying forever. Check the reason with
`journalctl --user -u fdm-notify-close.service`, fix it, then run
`systemctl --user reset-failed fdm-notify-close.service` and start it again.

## Remove

```sh
systemctl --user disable --now fdm-notify-close.service
rm ~/.local/bin/fdm-notify-close ~/.config/systemd/user/fdm-notify-close.service
systemctl --user daemon-reload
```

## Limitations

The watcher sees notifications that FDM sends directly to
`org.freedesktop.Notifications`. If a future FDM version sends them through the
XDG notification portal instead, the app name will not match and the watcher
will leave them alone.

## Tested

`tests/test-notify-close.sh` runs the watcher on a private D-Bus session bus
against a fake notification server. It checks that FDM notifications are closed
after the delay, that a replacement restarts the timer, that other applications'
notifications are left alone, and that an invalid delay falls back to the
default. It is skipped when `dbus-run-session`, `gdbus` or PyGObject is missing.

On Bazzite with Plasma 6.8.3, a simulated FDM notification was closed after
5 seconds and a notification from another app name was not closed early. It has
not been retested with a real FDM download.
