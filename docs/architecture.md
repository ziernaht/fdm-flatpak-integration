# Architecture

## Native messaging

Firefox resolves the native host from its manifest, checks the allowed extension ID, launches the absolute wrapper path, and exchanges framed messages over stdin/stdout. The wrapper uses `exec` so signals and exit status pass through to Flatpak. Do not add stdout logging or shell pipelines.

## URI handler

The desktop entry registers `x-scheme-handler/fdm-add`. The helper strips the optional `fdm-add:` prefix, permits HTTP(S), FTP, and magnet schemes, rejects whitespace/control characters, then passes the URL as one argument to FDM's GUI command.