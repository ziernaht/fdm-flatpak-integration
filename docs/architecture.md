# Architecture

## Native messaging

The FDM Firefox extension calls `connectNative`. In the confirmed Flatpak setup, Firefox sends native-messaging requests over D-Bus to host-side `xdg-native-messaging-proxy` at `org.freedesktop.NativeMessagingProxy`. The proxy reads the host manifest, checks the allowed extension ID, launches the absolute wrapper path, and exchanges framed messages over stdin/stdout. The wrapper uses `exec` so signals and exit status pass through to Flatpak's bundled `wenativehost`. Firefox's sandbox does not need direct filesystem access to the host manifest or wrapper when this proxy path works. Do not add stdout logging or shell pipelines.

## URI handler

The desktop entry registers `x-scheme-handler/fdm-add`. The desktop environment passes a URI to the helper, which strips the optional `fdm-add:` prefix, permits HTTP(S), FTP, and magnet schemes, rejects whitespace/control characters, then passes the URL as one argument to FDM's GUI command. This flow does not use Firefox native messaging.

## Evidence and limits

The inspected host had FDM Flatpak 6.36.0.7128 and an executable `wenativehost`; Firefox Flatpak 161.0 had FDM extension 3.3.13 active. Proxy logs showed `GetManifest` and `Start`, and D-Bus returned the expected manifest. These confirm dispatch through the proxy. No end-to-end download, POST, duplicate, retry/reconnect, or close/reopen test was performed. The bundled host path may change with FDM packaging.
