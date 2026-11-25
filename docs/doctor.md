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
| Firefox D-Bus permission | The effective Flatpak override does not allow `org.freedesktop.NativeMessagingProxy=talk` (the grant may be user- or system-scoped) |
| Host proxy package | `xdg-native-messaging-proxy` is not installed (checked with `rpm` or `dpkg`) |
| Manifest | The file is missing, is not valid JSON, or does not list the FDM extension ID |
| Wrapper | The path in the manifest is not an executable regular file |

These checks only warn, because the result can be wrong on some setups:

- The Firefox preference `widget.use-xdg-desktop-portal.native-messaging-proxy`
  is looked up in the Flatpak profile's `prefs.js` and `user.js`. The script
  checks the current Flatpak profile location (`config/mozilla/firefox`) and
  also the older `.mozilla/firefox` location. If no explicit value of `2` is
  recorded, the script cannot determine the effective default from these files
  alone; verify the value in `about:config`. Firefox writes `prefs.js` when
  it closes, so a recent preference change may not appear until then.
- The `fdm-add` helper is optional and only needed for `fdm-add:` links.

The script never writes files, never edits Firefox or FDM settings, and never
starts a download. It does start the FDM Flatpak briefly to look for the native
host, the same check the installer makes.
