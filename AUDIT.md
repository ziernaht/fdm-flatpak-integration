# Audit summary

## Static integration audit

- The native-host wrapper starts FDM's bundled `wenativehost` through Flatpak and forwards arguments unchanged.
- Firefox Flatpak uses the host-side `xdg-native-messaging-proxy` D-Bus service to resolve the manifest and launch the wrapper.
- The manifest restricts the caller to the official extension ID `fdm_ffext2@freedownloadmanager.org`.
- The `fdm-add` URI handler is separate from Firefox interception. It allows HTTP, HTTPS, FTP, and magnet schemes and rejects whitespace/control characters.
- Automated tests cover installer safety, rendered JSON/desktop files, dry-run, conflicts, symlinks, install/uninstall, the doctor script, and the notification watcher. They do not exercise the proprietary FDM download engine.

## Tested reference environment

- Bazzite, x86_64
- FDM Flatpak `org.freedownloadmanager.Manager` 6.36.0.7128
- Firefox Flatpak `org.mozilla.firefox` 161.0
- Official FDM Firefox extension 3.3.13
- Host-side `xdg-native-messaging-proxy` 0.1.0-1.fc44 (Fedora 44 RPM)

## Runtime summary (2026-11-25)

| Test | Result |
|---|---|
| Native host lookup/launch | Passed |
| Direct GET attachment | Passed |
| Duplicate same-URL click | Passed; FDM detected and aborted the duplicate after its choice prompt timed out |
| FDM restart while Firefox remained open | Passed; a subsequent GET completed in the restarted FDM process |
| POST form download | Completed with caveats; POST body reconstruction and segmented retry defects observed |
| Raw JSON/multipart POST | Not validated; source inspection shows only `requestBody.formData` is handled |

**Known issue:** the official extension reconstructs URL-encoded POST data with extra leading/trailing ampersands; FDM also attempts a second POST with a `Range` header for segmented downloading. The test server correctly ignored Range on POST (RFC 9110 §14.2), returned HTTP 200, and FDM discarded the redundant segment while the first segment completed. Do not rely on intercepted POST submissions where replaying a request could have side effects. Exclude those sites from interception and let Firefox download directly.

See [the detailed runtime report](docs/runtime-verification.md) for request bodies, FDM log evidence, the HTTP standards reference, and the recommended workaround.

## Preservation

The four installed integration files were hash-checked after the tests and matched the captured pre-test hashes. No project source file or installed integration file was modified during runtime testing. All test fixtures were served from loopback.
