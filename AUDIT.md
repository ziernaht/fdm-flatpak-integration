# Static audit

- Wrapper delegates to `flatpak run --command=/app/extra/opt/freedownloadmanager/wenativehost org.freedownloadmanager.Manager` and forwards arguments unchanged.
- FDM Flatpak `6.36.0.7128` was installed; target `wenativehost` was confirmed present and executable inside the Flatpak.
- Both source shell scripts passed `sh -n`; original native-host manifest parsed as valid JSON.
- Tests check shell syntax, rendered JSON and fields, dry-run, and install/uninstall in a temporary HOME.
- Manifest restricts the caller to `fdm_ffext2@freedownloadmanager.org` and declares stdio transport.
- `fdm-add` rejects unsupported schemes and whitespace/control characters, and quotes the URL as one GUI argument.
- No FDM XPI was found under the inspected default Firefox profile path, so extension-side behavior was not audited.

## Limitations

No end-to-end Firefox download or native-messaging protocol test was performed. No valid URI was passed to the helper during tests. The Flatpak-internal host path may change with upstream packaging and should be rechecked when packaging changes. Original files are preserved in `reference/original/`.