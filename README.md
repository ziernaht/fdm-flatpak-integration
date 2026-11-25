# FDM Flatpak integration

Independent per-user glue for Free Download Manager (FDM) installed as a Flatpak on Bazzite/Linux. FDM itself is proprietary; this repository does not include or redistribute FDM and is not affiliated with its publisher.

## Two separate flows

1. **Firefox native messaging:** Firefox reads `org.freedownloadmanager.fdm5.cnh.json` from `~/.mozilla/native-messaging-hosts/`, starts the executable in its `path`, and communicates over stdin/stdout. The wrapper runs Flatpak's bundled `wenativehost`. Native messaging uses framed binary messages on stdout: never print diagnostics there.
2. **Direct URI handler:** a `fdm-add:` link is dispatched through the desktop entry to `~/.local/bin/fdm-add`. The helper validates the scheme and whitespace/control characters, then starts FDM's GUI command with the URL as one quoted argument. This is not the Firefox native-messaging path.

The wrapper and helper retain the commands and URL allowlist from the four snapshots in `reference/original/`. Their manifest fields and validation rules are visible in those files. Firefox dispatch and protocol behavior follow native-messaging and desktop-entry conventions, but this repository has not verified that a specific Firefox extension version uses the expected protocol.

## Verified environment

On the inspected Bazzite machine, FDM Flatpak `org.freedownloadmanager.Manager` was installed from Flathub, x86_64 stable, version `6.36.0.7128`. `/app/extra/opt/freedownloadmanager/wenativehost` existed and was executable inside the Flatpak. Source shell scripts passed `sh -n`; the source manifest parsed as JSON. This is a static/launch-path check, not an end-to-end browser download test. The in-container path is packaging-specific and may change.

## Requirements and assumptions

Requirements: Linux with POSIX `sh`, Flatpak, the FDM app `org.freedownloadmanager.Manager`, and Firefox plus the compatible FDM extension for native messaging. `python3` is used by the test suite to parse rendered JSON. `notify-send` is optional and is used only to show a rejection notice. The installer checks that the Flatpak app is installed; executable availability inside it was verified separately for the audited version. Assumptions: Firefox uses the standard per-user native-host directory and the named extension ID is the intended caller. Neither assumption has been confirmed against a live browser/extension protocol session.

## Install

`install.sh` defaults to a dry run. Review planned paths, then run `./install.sh --apply` to install per-user files. It checks that `flatpak info org.freedownloadmanager.Manager` succeeds and does not use sudo. It preserves the current layout: wrapper at `$HOME/fdm-native-host-wrapper.sh`, manifest under `$HOME/.mozilla/native-messaging-hosts/`, helper under `$HOME/.local/bin/`, and desktop entry under `$HOME/.local/share/applications/`. Identical files are skipped; differing files stop installation without replacement. Path rendering supports printable HOME paths including spaces; control characters and `|` are rejected.

Uninstall with `./install.sh --uninstall`. It removes only files whose contents match the generated project files; differing files are left untouched. Restart Firefox after changing the native host. See [AUDIT.md](AUDIT.md), [architecture](docs/architecture.md), and [security](docs/security.md).

## Security

The manifest allows only the FDM extension ID to request this native host. The wrapper passes native-messaging arguments through unchanged, so stdout must remain reserved for protocol data. The URI helper accepts only HTTP, HTTPS, FTP, and magnet schemes, rejects whitespace/control characters, quotes the URL as one argument, and does not use `eval`. Review any URL before sending it to FDM. The installer writes only under `$HOME`, checks for existing-file conflicts, and never uses elevated privileges. FDM is proprietary and must be obtained separately; this repository is an independent helper and is not affiliated with its publisher.

## Tests

Run `./tests/test.sh`. Tests use a temporary HOME for installer writes and never launch FDM with an accepted URL. They use a fake `flatpak` command and check only an invalid URI against the helper.

## Troubleshooting

- If Firefox reports that the native host is missing, confirm the manifest exists under `~/.mozilla/native-messaging-hosts/`, its `path` points to an executable wrapper, and restart Firefox.
- If native messaging starts but does not work, confirm the extension ID matches `allowed_extensions`. This repository has not tested protocol compatibility with an extension release.
- If an `fdm-add:` link is rejected, the helper accepts only HTTP, HTTPS, FTP, and magnet schemes without whitespace or control characters. Confirm the desktop entry is installed and that the system has associated the scheme with “FDM Add.”
- If installation stops on a differing file, inspect that file and move it aside yourself before retrying. The installer deliberately does not replace it.
- If an update changes FDM's bundled `wenativehost` location, update the wrapper after confirming the new Flatpak path.