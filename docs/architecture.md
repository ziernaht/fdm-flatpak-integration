# Architecture

## Native messaging

The official FDM Firefox extension calls `connectNative`. In the tested Flatpak setup, Firefox sends native-messaging requests over D-Bus to the host-side `xdg-native-messaging-proxy` service at `org.freedesktop.NativeMessagingProxy`. The proxy reads the host manifest, checks the allowed extension ID, launches the wrapper, and exchanges framed messages over stdin/stdout. The wrapper uses `exec` to run FDM's bundled `wenativehost` and forwards arguments unchanged. Firefox does not need direct filesystem access to the host manifest or wrapper when this proxy route is configured.

Native-messaging stdout is protocol data. Diagnostics must go to stderr; do not add pipelines or logging to the wrapper.

## Download interception

The native host does not itself decide which browser downloads to intercept. That behaviour lives in the proprietary FDM Firefox extension and FDM application:

1. The extension observes Firefox web request/download events.
2. It captures request metadata and, for supported form submissions, reconstructs POST data.
3. It sends a create-download task to FDM through the native host.
4. FDM performs the actual HTTP transfer and manages the download.

This separation matters when diagnosing problems: successful proxy/host launch proves only the transport path. It does not prove that the extension captured an HTTP request correctly or that FDM can replay it.

## URI handler

The desktop entry registers `x-scheme-handler/fdm-add`. The desktop environment passes a URI to the helper, which strips the optional `fdm-add:` prefix, permits HTTP(S), FTP, and magnet schemes, rejects whitespace/control characters, then passes the URL as one argument to FDM's GUI command. This flow does not use Firefox native messaging.

## Verified reference environment

- Bazzite x86_64
- FDM Flatpak `org.freedownloadmanager.Manager` 6.36.0.7128
- Firefox Flatpak `org.mozilla.firefox` 161.0
- Official FDM Firefox extension 3.3.13
- Host-side `xdg-native-messaging-proxy`

Runtime tests confirmed GET interception, duplicate detection, and a successful GET download after restarting FDM while Firefox remained open. POST interception is unreliable; see [runtime verification](runtime-verification.md#post-limitations). These results apply to the versions listed above and are not a guarantee for other releases.

The FDM-bundled host path `/app/extra/opt/freedownloadmanager/wenativehost` is packaging-specific and may change in future FDM Flatpak versions.
