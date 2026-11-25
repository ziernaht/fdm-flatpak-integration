# Static audit

- Wrapper delegates to `flatpak run --command=/app/extra/opt/freedownloadmanager/wenativehost org.freedownloadmanager.Manager` and forwards arguments unchanged.
- FDM Flatpak `6.36.0.7128` was installed; target `wenativehost` was confirmed present and executable inside the Flatpak.
- The inspected Firefox Flatpak `org.mozilla.firefox` 161.0 has official extension `fdm_ffext2@freedownloadmanager.org` 3.3.13 installed and active.
- Host `xdg-native-messaging-proxy` runs as D-Bus service `org.freedesktop.NativeMessagingProxy`; Firefox has D-Bus `talk` permission. Logs show `GetManifest` and `Start` for the FDM host, and direct D-Bus `GetManifest` returns the expected manifest.
- Firefox cannot directly read the host manifest or wrapper from its sandbox; direct filesystem access is unnecessary when the proxy path works.
- Tests check shell syntax, rendered JSON and exact reference snapshots, desktop validation, dry-run, and install/uninstall in temporary HOME directories.
- Manifest restricts the caller to `fdm_ffext2@freedownloadmanager.org` and declares stdio transport.
- `fdm-add` rejects unsupported schemes and whitespace/control characters, and quotes the URL as one GUI argument.
- Reference snapshots use a neutral example home path instead of the original machine-specific account path.

## Limitations

No end-to-end download, POST, duplicate, reconnect/retry, or close/reopen test was performed. No valid URI was passed to the helper during tests. The proxy logs confirm manifest lookup and host start, not a successful download. The Flatpak-internal host path may change with upstream packaging and should be rechecked when packaging changes. Sanitized baseline snapshots are preserved in `reference/original/`.
