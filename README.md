# FDM Flatpak integration

Independent per-user glue for Free Download Manager (FDM) installed as a Flatpak on Bazzite/Linux. FDM itself is proprietary; this repository does not include or redistribute FDM and is not affiliated with its publisher.

## Two separate flows

1. **Firefox native messaging:** the FDM extension calls `connectNative`. Firefox's Flatpak sends the request to the host-side `xdg-native-messaging-proxy` over the `org.freedesktop.NativeMessagingProxy` D-Bus service. The proxy finds the host manifest in `~/.mozilla/native-messaging-hosts/`, launches the wrapper, and the wrapper starts the FDM Flatpak's bundled `wenativehost`. The native-messaging stream uses framed messages on stdout, so diagnostics must stay on stderr. Firefox does not need direct access to the host manifest or wrapper when this proxy route works.
2. **Direct URI handler:** an `fdm-add:` link is dispatched through `fdm-add.desktop` to `~/.local/bin/fdm-add`. The helper validates the scheme and whitespace/control characters, then starts FDM's GUI command with the URL as one argument. This is separate from Firefox native messaging.

The wrapper and helper retain the original commands and URI behavior in `reference/original/`. Their manifest fields and validation rules are visible in those files.

## Verified environment

Confirmed on the inspected Bazzite machine: FDM Flatpak `org.freedownloadmanager.Manager` from Flathub, x86_64 stable, version `6.36.0.7128`; its `/app/extra/opt/freedownloadmanager/wenativehost` exists and is executable. Firefox Flatpak `org.mozilla.firefox` version `161.0` has official extension `fdm_ffext2@freedownloadmanager.org` version `3.3.13` installed and active. The host proxy is running as `org.freedesktop.NativeMessagingProxy`; Firefox's D-Bus permission includes `talk`, proxy logs show `GetManifest` and `Start` for this host, and a direct D-Bus manifest request returns the expected manifest. These observations confirm the launch path, not successful downloads or full extension protocol behavior. The in-container executable path is packaging-specific and can change.

## Requirements and assumptions

Requirements: Linux with POSIX `sh`, Flatpak, the FDM app `org.freedownloadmanager.Manager`, and Firefox plus the compatible FDM extension for native messaging. Firefox Flatpak's proxy D-Bus permission must be configured for this architecture. `python3` is used by the test suite; `notify-send` is optional for rejection notices. The installer verifies the Flatpak app and bundled host before writing. The observed proxy and extension activity confirms Firefox reached the proxy's manifest/start path. No end-to-end download, POST, duplicate, reconnect/retry, or close/reopen test has been run.

## Install

`install.sh` defaults to a dry run. Review planned paths, then run `./install.sh --apply` to install per-user files. It checks that the Flatpak app and bundled host are available and does not use sudo. It installs the wrapper at `$HOME/fdm-native-host-wrapper.sh`, manifest under `$HOME/.mozilla/native-messaging-hosts/`, helper under `$HOME/.local/bin/`, and desktop entry under `$HOME/.local/share/applications/`. Identical files are skipped; differing files stop installation without replacement. Symlink destinations and symlinked parent components are refused. Printable ASCII HOME paths are supported; control and non-ASCII characters are rejected.

Uninstall with `./install.sh --uninstall`. It removes only files whose contents match the generated project files; differing files are left untouched. Restart Firefox after changing the native host. See [AUDIT.md](AUDIT.md), [architecture](docs/architecture.md), and [security](docs/security.md).

## Security

The manifest allows only the FDM extension ID to request this native host. The wrapper passes native-messaging arguments through unchanged, so stdout must remain protocol data. The URI helper accepts only HTTP, HTTPS, FTP, and magnet schemes, rejects whitespace/control characters, quotes the URL as one argument, and does not use `eval`. The proxy is security-sensitive: its D-Bus `talk` permission exposes host native-messaging manifests and services to the sandboxed browser. Each exposed host expands what browser code can reach on the host, so do not broaden the permission without understanding that access. This project does not change Firefox permissions. The installer writes only under `$HOME` and does not use elevated privileges. FDM is proprietary; this independent helper is not affiliated with its publisher.

## Tests

Run `./tests/test.sh`. Tests write only to temporary directories, use a fake `flatpak` command, validate generated JSON and desktop entries, and never run FDM, the real Flatpak command, or the helper with a valid URL. `desktop-file-validate` is used when installed.

## Troubleshooting

- If Firefox reports that the native host is missing, confirm the manifest exists under `~/.mozilla/native-messaging-hosts/`, its path points to an executable wrapper, the host proxy is running, and Firefox's existing D-Bus permission allows it to talk to `org.freedesktop.NativeMessagingProxy`. Restart Firefox after changing host files.
- If native messaging starts but does not work, check proxy logs for `GetManifest` and `Start`, and confirm the extension ID matches `allowed_extensions`. Those logs show dispatch, not successful transfer or download behavior.
- If an `fdm-add:` link is rejected, the helper accepts only HTTP, HTTPS, FTP, and magnet schemes without whitespace or control characters. Confirm the desktop entry is installed and that the system has associated the scheme with “FDM Add.”
- If installation stops on a differing file, inspect that file and move it aside yourself before retrying. The installer deliberately does not replace it.
- If an update changes FDM's bundled `wenativehost` location, update the wrapper after confirming the new Flatpak path.

The installer preflights all four destinations before making changes, but filesystem failures, storage errors, or concurrent changes can still interrupt a multi-file install after some files were written. Re-run the installer after resolving the reported problem; identical files are skipped.
