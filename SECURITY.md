# Security policy

## Reporting a vulnerability

Please report security problems privately through GitHub's **Security → Report a
vulnerability** form on this repository. If that option is not available, open
an issue that describes the problem in general terms, without exploit details,
and ask for a private channel.

## Scope

In scope:

- `install.sh`, including path handling, symlink checks and overwrite protection.
- `link-handler/fdm-add`, including URL validation and argument handling.
- The native-messaging wrapper and manifest templates.
- `scripts/fdm-doctor.sh`, which is meant to be read-only.
- `notification-watcher/fdm-notify-close` and `fdm-notify-close.service`, which
  monitor notification traffic on the session D-Bus.

Out of scope (please report these upstream):

- Bugs in the proprietary FDM application or the official FDM Firefox extension,
  including the POST handling described in
  [docs/runtime-verification.md](docs/runtime-verification.md#post-limitations).
- Weaknesses in `xdg-native-messaging-proxy` itself. See the
  [upstream project](https://github.com/flatpak/xdg-native-messaging-proxy).

Please never include private download URLs, cookies, tokens or credentials in a
report.
