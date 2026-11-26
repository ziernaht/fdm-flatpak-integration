# Notification watcher (optional)

FDM can request a very long display time for its notifications (109 seconds was
observed for "Download added"). This optional systemd user service closes
notifications sent under the app name `Free Download Manager` 5 seconds after
they appear. This includes FDM error notifications.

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

## Check

```sh
systemctl --user status fdm-notify-close.service
notify-send -t 60000 -a "Free Download Manager" "Watcher test" "Closes after 5 seconds"
```

## Remove

```sh
systemctl --user disable --now fdm-notify-close.service
rm ~/.local/bin/fdm-notify-close ~/.config/systemd/user/fdm-notify-close.service
systemctl --user daemon-reload
```

## Tested

On Bazzite with Plasma 6.8.3, a simulated FDM notification was closed after
5 seconds and a notification from another app name was not closed early. It has
not been retested with a real FDM download, and there are no automated tests.
