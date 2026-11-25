# Security notes

- The native-messaging manifest restricts the caller to the FDM Firefox extension ID.
- The wrapper forwards native-messaging arguments without interpreting them.
- The URI helper uses a scheme allowlist, rejects whitespace/control characters, quotes the URL, and does not use `eval`.
- Native-host stdout is protocol data; diagnostics belong on stderr.
- Firefox Flatpak reaches the host manifest and native host through the host-side `xdg-native-messaging-proxy` D-Bus service. Direct host filesystem access from Firefox's sandbox is not required for this supported route.
- The proxy is security-sensitive. D-Bus `talk` access exposes host native-messaging manifests and services to the sandboxed browser; every exposed host can expand the browser's host-side reach. Do not broaden this permission casually. This project does not change it.
- FDM is proprietary and installed separately via Flatpak.
