# Doctor script

`scripts/fdm-doctor.sh` checks the setup without changing anything. Run it after
the host-proxy setup and the installer, or whenever Firefox says the FDM native
host is missing:

~~~sh
sh ./scripts/fdm-doctor.sh
~~~

It prints `[ OK ]`, `[WARN]` or `[FAIL]` for each check and exits with status 1
if any check fails. Warnings do not change the exit status.

| Check | Fails when |
|---|---|
| `flatpak` command | Flatpak is missing |
| FDM Flatpak and its bundled `wenativehost` | FDM is not installed, or an update moved the native host |
| Firefox Flatpak and version | Firefox is not installed or older than 157 |
| Firefox D-Bus permission | `flatpak info --show-permissions` fails, or `[Session Bus Policy]` shows neither `org.freedesktop.NativeMessagingProxy=talk` nor `=own` in the effective permissions |
| Host proxy | `org.freedesktop.NativeMessagingProxy.service` is absent from `XDG_DATA_DIRS` and `xdg-native-messaging-proxy` is not installed according to `rpm`, `dpkg` or `pacman` |
| Firefox preference | `widget.use-xdg-desktop-portal.native-messaging-proxy` is explicitly `0` (disabled) in the default profile |
| Manifest | The file is missing, is not a valid JSON object, does not have `name` `"org.freedownloadmanager.fdm5.cnh"` and `type` `"stdio"`, or does not list the FDM extension ID in `allowed_extensions` |
| Wrapper | The manifest `path` is not a string, is not absolute, or is not an executable regular file |

Flatpak queries run with `LC_ALL=C`, so a translated `flatpak info` output does
not hide the Firefox version.

## Firefox preference

The preference is read from the default profile selected by `profiles.ini`.
Firefox 67+ uses the `Default` path in its `[Install...]` section for each
installation; the older `ProfileN Default=1` marker is used only when no
installation sections exist. If multiple installation sections are present, or
the sole section has no `Default` path, the script warns rather than guessing
which profile belongs to this Flatpak. Both the current Flatpak profile location
(`config/mozilla/firefox`) and the older `.mozilla/firefox` location are checked.

Firefox applies `user.js` after `prefs.js`, so a value in `user.js` wins; within
one file the last assignment wins. The doctor follows the same order:

| Effective value | Result |
|---|---|
| `2` (auto-detect, recommended) | OK |
| `1` (always use the proxy) | OK, with a note that `2` is recommended |
| `0` (never) | Failure |
| another value | Warning |
| not recorded | Warning: verify the effective value in `about:config`; Firefox may write `prefs.js` only when it closes |

## Other warnings

- If Flatpak cannot report the Firefox version, the version check warns.
- If no D-Bus service file is found and none of `rpm`, `dpkg` or `pacman` is available, the host proxy cannot be checked.
- Without `python3`, the script uses a limited manifest fallback and warns
  that it cannot fully validate the JSON.
- Symlinked manifest or wrapper files produce a warning.
- The `fdm-add` helper and desktop entry are optional and only needed for `fdm-add:` links.

The script never writes files, never edits Firefox or FDM settings, and never
starts a download. It does start the FDM Flatpak briefly to look for the native
host, the same check the installer makes.
