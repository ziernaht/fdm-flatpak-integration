# Audit and runtime verification

## Static integration audit

- The native-host wrapper delegates to `flatpak run --command=/app/extra/opt/freedownloadmanager/wenativehost org.freedownloadmanager.Manager` and forwards all arguments unchanged.
- The FDM Flatpak's bundled `wenativehost` exists and was executable on the reference host.
- Firefox Flatpak uses the host-side `xdg-native-messaging-proxy` through the `org.freedesktop.NativeMessagingProxy` D-Bus service. The host manifest restricts the caller to `fdm_ffext2@freedownloadmanager.org`.
- The official Firefox extension was installed and enabled. Its native-host handshake and settings popup loaded, and it was able to submit download jobs to FDM.
- The `fdm-add` URI helper is a separate path from Firefox interception. It rejects unsupported schemes and whitespace/control characters, quotes the URL as one argument, and does not use `eval`.
- Installer tests cover shell syntax, rendered JSON and desktop entries, dry-run, conflicts, symlinks, install/uninstall, and URL input validation in temporary home directories. They do not run a real download.

## Runtime test environment

Test date: **2026-11-25**  
Platform: **Bazzite, x86_64**  
FDM Flatpak: `org.freedownloadmanager.Manager` **6.36.0.7128**  
Firefox Flatpak: `org.mozilla.firefox` **161.0**  
Official FDM Firefox extension: **3.3.13**  
Host proxy: **xdg-native-messaging-proxy 0.1.0-1.fc44** (Fedora 44 RPM)

## Runtime results

| Test | Result | Evidence |
|---|---|---|
| Native host lookup/launch | Passed | Proxy resolves manifest and starts bundled `wenativehost` |
| Direct GET download | Passed | Test attachment was intercepted and completed in FDM |
| Duplicate same-URL click | Passed | FDM identified the second submission as existing download #101; popup timed out and the duplicate was aborted |
| FDM process restart with Firefox left open | Passed | Native host remained active; subsequent GET became completed FDM job #103 |
| POST form download | Limited / unreliable | See below |
| Raw JSON or multipart POST | Not verified; source inspection indicates unsupported body handling | Extension code reads `requestBody.formData`, not `requestBody.raw` |

## POST limitations

The installed official extension version 3.3.13 was inspected in its XPI, principally `src/js/dldsinterceptmgr.js`:

- `buildRequestDetails` (around lines 474–506) reconstructs POST data.
- `returnDownload` (around lines 365–414) reissues the captured request through `browser.downloads.download`.
- `interceptIfRequiredByHeaders` (around lines 609–739) recognises downloadable responses and redirects the intercepted POST.

Its Firefox interception path:

1. Listens to `webRequest.onBeforeRequest` with the `requestBody` extra-info option.
2. For `POST`, reconstructs data only when `details.requestBody.formData` is available.
3. Builds a URL-encoded body by concatenating each field name, `=`, encoded value and `&`, with an additional leading `&`. In the test this changed the browser body from:

   ```text
   probe=fdm-post-range-verify-20261125&mode=download
   ```

   to:

   ```text
   &probe=fdm-post-range-verify-20261125&mode=download&
   ```

4. Passes that reconstructed body to FDM through the native host. FDM then issues the POST again to obtain the file.

A test server implementing HTTP correctly received the original browser POST, followed by the FDM POST. FDM then issued another POST for its second download section with `Range: bytes=2041990-`. The server ignored `Range` on POST and returned HTTP 200 with the full representation. FDM logged an error for the second section, while the first section completed the full response and the download entry was marked completed.

This behaviour is consistent with [RFC 9110 §14.2](https://www.rfc-editor.org/rfc/rfc9110.html#section-14.2): the `Range` field modifies GET semantics; GET is the only method for which range handling is defined. A recipient must ignore `Range` for methods without defined range semantics.

The earlier form POST test showed the same repeated-request pattern. A completed file does not make this workflow safe: the form action can be invoked more than once. The extension source does not process `requestBody.raw`, so this inspection does not establish support for JSON bodies, multipart/file-upload bodies, or other non-`formData` POSTs.

### User-facing workaround

For any site where a POST submission must occur exactly once, exclude that site from interception using the FDM extension's **“Don't catch downloads from this site”** option. Let Firefox perform the download. Do not use intercepted POST downloads for payments, one-time actions, job submissions, or other requests with server-side side effects.

### Responsibility boundary

The project wrapper only launches the bundled native host and forwards the native-messaging stream. The installer does not modify request bodies, HTTP methods, range headers, or FDM settings. No project-side code change can safely correct the observed POST body reconstruction or FDM's POST segmentation behaviour. These findings should be reported upstream to the FDM extension/FDM maintainers with a minimal reproducible case.

## Filesystem and configuration preservation

During runtime testing, the four installed integration files were hash-checked before and after testing and remained unchanged. No Firefox profile, FDM preference, browser permission, or installed integration file was modified as part of the investigation. Test fixtures were hosted locally on loopback.
