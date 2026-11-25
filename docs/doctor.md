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
| Firefox D-Bus permission | `flatpak info --show-permissions` does not show `org.freedesktop.NativeMessagingProxy=talk` in the effective permissions |
| Host proxy package | `xdg-native-messaging-proxy` is not installed (checked with `rpm` or `dpkg`) |
| Manifest | The file is missing, is not valid JSON, or does not list the FDM extension ID |
| Wrapper | The path in the manifest is not an executable regular file |

These checks produce warnings rather than failures:

- The Firefox preference `widget.use-xdg-desktop-portal.native-messaging-proxy`
  is checked in the default profile selected by `profiles.ini`. Firefox 67+
  uses the `Default` path in its `[Install...]` section for each installation;
  the older `ProfileN Default=1` marker is used only when no installation
  sections exist. If multiple installation sections are present, or the sole
  section has no `Default` path, the script warns rather than guessing which
  profile belongs to this Flatpak.
  The script checks the current Flatpak profile location
  (`config/mozilla/firefox`) and the older `.mozilla/firefox` location.
  If the preference is not explicitly recorded as `2`, verify its effective
  value in `about:config`; Firefox may write `prefs.js` only when it closes.
- If Flatpak cannot report the Firefox version, the version check warns.
- If neither `rpm` nor `dpkg` is available, the host proxy package cannot be checked.
- Without `python3`, the script uses a limited manifest fallback and warns
  that it cannot fully validate the JSON.
- The `fdm-add` helper is optional and only needed for `fdm-add:` links.

The script never writes files, never edits Firefox or FDM settings, and never
starts a download. It does start the FDM Flatpak briefly to look for the native
host, the same check the installer makes.
