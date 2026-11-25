# FDM Flatpak integration

**Connect the official Free Download Manager (FDM) Firefox extension to FDM when both apps are installed as Flatpaks on Linux.**

This project is a small, per-user compatibility layer. It is designed around Bazzite and similar Linux systems where Firefox Flatpak uses the host-side **xdg-native-messaging-proxy**. Bazzite is the reference environment inspected for this project; other distributions may need additional setup and have not been verified.

FDM is proprietary software. This project does not include, modify, or redistribute FDM and is not affiliated with Free Download Manager's publisher.

## What does this project do?

Firefox extensions cannot always start host programs directly because Flatpak applications run in a sandbox. The official FDM extension therefore needs a native-messaging host that Firefox can reach.

This project supplies that small bridge:

~~~text
Firefox + official FDM extension
              |
              v
Firefox's native-messaging connection
              |
              v
Host xdg-native-messaging-proxy
              |
              v
FDM native-host wrapper (this project)
              |
              v
FDM's own native host inside its Flatpak
              |
              v
Free Download Manager
~~~

The wrapper does not download files itself. It starts the native-messaging program that FDM already provides.

The installer also registers an optional **fdm-add:** link handler. That lets supported applications pass a download URL to FDM using a special link. It is separate from Firefox's extension connection.

## Before you install

You need:

1. **A Linux system with Flatpak.** The instructions below are written for Bazzite. Other distributions may work if they provide the same native-messaging proxy setup.
2. **FDM installed as a Flatpak**, with application ID **org.freedownloadmanager.Manager**.
3. **Firefox installed as a Flatpak**, with application ID **org.mozilla.firefox**.
4. **The official FDM extension installed in Firefox:** [Free Download Manager official extension on Mozilla Add-ons](https://addons.mozilla.org/firefox/addon/free-download-manager-addon/).
5. **The host native-messaging proxy already installed and available to Firefox.** Firefox Flatpak must be configured to use **xdg-native-messaging-proxy** and have permission to talk to the **org.freedesktop.NativeMessagingProxy** D-Bus service.

You can check that the two Flatpak applications are installed by running:

~~~sh
flatpak info org.freedownloadmanager.Manager
flatpak info org.mozilla.firefox
~~~

If either command says that the application is not installed, install it from Flathub using your software centre or the Flatpak command line before continuing.

### Important: the native-messaging proxy is a separate prerequisite

**The installer in this repository does not install the proxy or change Firefox's Flatpak permissions.** It only installs the FDM-specific files described below.

The proxy runs outside the browser sandbox and can make host native-messaging applications available to sandboxed apps. Giving Firefox access to it is security-sensitive: it can expose host native-messaging hosts beyond this FDM integration. Read the [proxy project's security warning](https://github.com/flatpak/xdg-native-messaging-proxy#security) and your distribution's guidance before enabling it.

On the reference Bazzite setup, this proxy route and the required Firefox D-Bus permission were already present. If they are not present on your system, set them up using your distribution's instructions first. Do not grant broad host filesystem or unrestricted D-Bus access as a workaround.

## Installation

The installer is deliberately cautious. It first shows what it would do, does not use **sudo**, and refuses to overwrite files that already exist with different contents.

### 1. Get the project files

**Option A — using Git:**

~~~sh
git clone https://github.com/ziernaht/fdm-flatpak-integration.git
cd fdm-flatpak-integration
~~~

**Option B — without Git:**

Open this repository on GitHub, select **Code → Download ZIP**, extract the ZIP, and open a terminal in the extracted **fdm-flatpak-integration** folder.

### 2. Preview the installation

Run this from the project folder:

~~~sh
sh ./install.sh
~~~

This is a **dry run**. It does not install or remove anything. It displays the four per-user files that would be created or skipped.

The installer uses these locations:

| File | Purpose |
|---|---|
| **~/fdm-native-host-wrapper.sh** | Starts FDM's native host through Flatpak |
| **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json** | Tells Firefox where the wrapper is |
| **~/.local/bin/fdm-add** | Handles fdm-add: links |
| **~/.local/share/applications/fdm-add.desktop** | Registers the link handler with the desktop |

Check the preview. If it reports a conflicting file or an unsafe path, stop and read the message rather than trying to force the installation.

### 3. Install the files

When the preview looks right, run:

~~~sh
sh ./install.sh --apply
~~~

The installer checks that the FDM Flatpak and its bundled native-host executable are present before writing files. It installs only in your home directory. **No administrator password or sudo is required.**

Safety behaviour:

- Files that already match are skipped.
- Existing files with different contents are never overwritten.
- Symlink destinations and symlinked parent directories are refused.
- The installer checks all four destinations before it starts writing.

If a destination contains a different file, inspect it and make your own backup before deciding what to do. The installer will not replace it automatically.

### 4. Restart Firefox and test

Close and reopen Firefox after installing the native host. Make sure FDM is available, then try a normal direct HTTP or HTTPS file download from a site you trust.

When the integration works, the download should be handed to FDM rather than remaining in Firefox's built-in download list.

The optional **fdm-add:** handler is separate. It is used only by applications or links that explicitly open that URI scheme.

## Uninstall

From the project folder, run:

~~~sh
sh ./install.sh --uninstall
~~~

The uninstaller removes only files that still match the versions generated by this project. If you have edited one of those files, it leaves it in place. It does not uninstall Firefox, FDM, the FDM extension, or the host native-messaging proxy.

## Troubleshooting

### Firefox says the FDM native host is missing

Check the prerequisites first:

- Firefox and FDM are installed as Flatpaks.
- The official FDM Firefox extension is installed and enabled.
- The host-side xdg-native-messaging-proxy is installed and running.
- Firefox is configured to use the proxy and has the required D-Bus permission.
- The manifest exists at **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json**.
- The wrapper named in that manifest exists and is executable.

Restart Firefox after changing native-messaging files or proxy settings. The [architecture notes](docs/architecture.md) describe the connection in more detail.

### The installer says a file already exists or differs

This is intentional protection. The installer will not silently replace an existing configuration. Inspect the path reported by the installer, make a backup if appropriate, and only move the conflicting file out of the way if you are sure you want the project version installed.

### Firefox starts the host, but downloads still do not reach FDM

A proxy log showing **GetManifest** or **Start** means Firefox reached the proxy's lookup or launch path. It does **not** prove that an actual download was transferred successfully. Check the FDM extension, FDM itself, and the host/proxy logs before reinstalling the files.

### FDM updates and the integration stops working

The wrapper currently uses the native-host path observed inside the FDM Flatpak:

**/app/extra/opt/freedownloadmanager/wenativehost**

FDM may change this path in a future release. Check the new Flatpak contents before changing the wrapper; do not guess a replacement path.

### An fdm-add: link is rejected

The helper accepts only HTTP, HTTPS, FTP, and magnet links. It rejects links containing whitespace or control characters. Also check that the desktop environment recognises the installed **FDM Add** link handler.

## What has and has not been tested

The reference Bazzite setup was inspected with:

- FDM Flatpak **org.freedownloadmanager.Manager**, version **6.36.0.7128**
- Firefox Flatpak **org.mozilla.firefox**, version **161.0**
- Official FDM Firefox extension, version **3.3.13**

The native-messaging proxy returned the expected manifest and logged requests to find and start this host. This verifies the **lookup and launch path**.

The following real-world behaviours have **not** yet been confirmed end to end:

- A normal Firefox download completing through FDM
- POST-based downloads
- Duplicate-submission behaviour
- Recovery after FDM is closed and reopened
- Reconnection after restarting Firefox

Treat the versions above as the inspected reference setup, not a guarantee that every Linux distribution or future app version will work unchanged.

## Security and design

- The native-messaging manifest allows only the official FDM extension ID to request this FDM host.
- The wrapper forwards the native-messaging arguments to FDM without changing the message stream. Standard output is reserved for protocol messages; diagnostics must not be printed there.
- The fdm-add: helper allows only HTTP, HTTPS, FTP, and magnet schemes, rejects whitespace/control characters, and passes the URL as one argument.
- The installer writes under your home directory and does not require elevated privileges.
- This project does not install FDM, change Firefox's Flatpak permissions, or broaden the native-messaging proxy's access.

For more detail, see [Architecture](docs/architecture.md), [Security notes](docs/security.md), and the original reference files in **reference/original/**.

## Run the tests (optional)

The test suite is intended for contributors or anyone checking a change to the project:

~~~sh
sh ./tests/test.sh
~~~

It uses temporary directories and a fake Flatpak command. It does not launch the real FDM application or run a valid download. Python 3 is required; **desktop-file-validate** is used when available.

## Contributing and reporting problems

Bug reports are most useful when they include:

- Your Linux distribution and version
- Whether Firefox and FDM are Flatpaks
- Firefox, FDM, and FDM extension versions
- The exact error message and relevant proxy logs

Do not include private download URLs, authentication tokens, or other sensitive information in an issue.
