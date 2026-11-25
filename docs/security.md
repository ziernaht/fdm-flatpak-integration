# Security notes

- The native-messaging manifest restricts the caller to the FDM Firefox extension ID.
- The wrapper forwards native-messaging arguments without interpreting them.
- The URI helper uses a scheme allowlist, rejects whitespace/control characters, quotes the URL, and does not use `eval`.
- Native-host stdout is protocol data; diagnostics belong on stderr.
- FDM is proprietary and installed separately via Flatpak.