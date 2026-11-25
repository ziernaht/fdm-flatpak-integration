# FDM Flatpak integration

Connect the official Free Download Manager (FDM) Firefox extension to FDM when both applications are installed as Flatpaks on Linux.

**Reference platform:** Bazzite. Other distributions may work, but they have not been verified.

> **Important:** This project is a small compatibility layer, not a complete one-click setup. You must already have the host-side **xdg-native-messaging-proxy** installed and configured for Firefox Flatpak. This installer does not install or configure that proxy.

## At a glance

1. Install FDM and Firefox as Flatpaks.
2. Install the official FDM extension in Firefox.
3. Make sure Firefox Flatpak can use the host's xdg-native-messaging-proxy.
4. Download this repository and preview the changes.
5. Apply the integration and restart Firefox.

The installer works only in your home directory. It does not use sudo, change Flatpak permissions, or modify FDM itself.

## What this integration does

Firefox extensions use **native messaging** to communicate with programs outside the browser. Flatpak's sandbox means Firefox cannot simply start a host program as though it were an ordinary desktop application.

This project adds the FDM-specific bridge:

~~~text
Firefox + official FDM extension
              |
              v
Firefox native-messaging connection
              |
              v
Host xdg-native-messaging-proxy
              |
              v
FDM wrapper installed by this project
              |
              v
FDM's bundled native host inside its Flatpak
              |
              v
Free Download Manager
~~~

The wrapper starts the native host already bundled with FDM. It does not download files itself.

There is also an optional **fdm-add:** desktop link handler. It lets another application pass a supported download URL to FDM. This is separate from Firefox's extension connection.

## Before installing

You need all of the following:

- A Linux desktop with Flatpak.
- FDM installed as the Flatpak **org.freedownloadmanager.Manager**.
- Firefox installed as the Flatpak **org.mozilla.firefox**.
- The official [FDM extension for Firefox](https://addons.mozilla.org/firefox/addon/free-download-manager-addon/).
- The host-side **xdg-native-messaging-proxy**, already installed and configured so Firefox Flatpak can reach the **org.freedesktop.NativeMessagingProxy** D-Bus service.

You can check the two applications with:

~~~sh
flatpak info org.freedownloadmanager.Manager
flatpak info org.mozilla.firefox
~~~

If either command reports that the application is not installed, install it through your software centre or Flatpak before continuing.

### The native-messaging proxy is a separate requirement

**Do not skip this step.** Installing this repository alone will not make native messaging work if Firefox cannot reach the host proxy.

The proxy runs on the host and provides native-messaging hosts to sandboxed applications. Giving Firefox access to it is security-sensitive because it can expose host-side native-messaging services to the browser. Read the [proxy project's security notes](https://github.com/flatpak/xdg-native-messaging-proxy#security) and your distribution's documentation before enabling it.

On the reference Bazzite setup, the proxy and the required Firefox D-Bus permission were already configured. This project does not create that setup. Do not grant broad filesystem access or unrestricted D-Bus permissions as a workaround.

## Install

### 1. Download the project

**Option A — Git**

~~~sh
git clone https://github.com/ziernaht/fdm-flatpak-integration.git
cd fdm-flatpak-integration
~~~

**Option B — ZIP download**

On the repository's GitHub page, choose **Code → Download ZIP**. Extract the archive, open a terminal in the extracted **fdm-flatpak-integration** folder, and continue below.

### 2. Preview the installation

Run:

~~~sh
sh ./install.sh
~~~

This is the default **dry run**. It does not install, overwrite, or remove anything. It shows which files would be created and which existing files would be skipped.

The installer plans to create these four per-user files:

| Location | What it is for |
|---|---|
| **~/fdm-native-host-wrapper.sh** | Starts FDM's bundled native-messaging host through Flatpak |
| **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json** | Tells the proxy where the FDM wrapper is and which extension may use it |
| **~/.local/bin/fdm-add** | Handles supported fdm-add: links |
| **~/.local/share/applications/fdm-add.desktop** | Registers the fdm-add: link handler with the desktop |

Read the preview before proceeding. If the installer reports a conflict, a symlink, or an unsafe path, stop and inspect the reported location. Do not try to force the installation.

### 3. Apply the installation

When the preview looks correct, run:

~~~sh
sh ./install.sh --apply
~~~

Before writing files, the installer checks that:

- The Flatpak command is available.
- FDM's Flatpak, **org.freedownloadmanager.Manager**, is installed.
- FDM's bundled native-host executable exists and is executable inside the Flatpak.

It then installs the four files under your home directory. **No sudo or administrator password is needed.**

The installer is deliberately conservative:

- Files that already match are left alone.
- Files with different contents are never overwritten.
- Symlink destinations and symlinked parent directories are rejected.
- All four destinations are checked before the installer starts writing.

The installer does not check whether Firefox, the FDM extension, or the host proxy is installed and configured. Check those prerequisites yourself before testing.

### 4. Restart Firefox

Close Firefox completely and open it again so it can discover the native host.

Then test with a direct HTTP or HTTPS file link from a site you trust. The intended result is for the FDM extension to hand the download to FDM. **A completed end-to-end download has not yet been verified on the reference setup**; see [Testing status](#testing-status) below.

The optional fdm-add: handler is independent. It is used only when an application opens that URI scheme; it does not intercept every link you click.

## Uninstall

Open a terminal in the project folder and run:

~~~sh
sh ./install.sh --uninstall
~~~

The uninstaller removes only files whose contents still match the versions generated by this project. If you edited one of the installed files, it leaves that file in place.

Uninstalling does not remove Firefox, FDM, the FDM extension, or xdg-native-messaging-proxy. It also does not change Firefox's Flatpak permissions.

To see the available options:

~~~sh
sh ./install.sh --help
~~~

## Troubleshooting

### Firefox says the FDM native host is missing

Check each of these items:

1. Firefox and FDM are installed as Flatpaks.
2. The official FDM extension is installed and enabled in Firefox.
3. The host-side xdg-native-messaging-proxy is installed and running.
4. Firefox is configured to use the proxy and has permission to talk to **org.freedesktop.NativeMessagingProxy**.
5. The manifest exists at **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json**.
6. The wrapper path recorded in that manifest exists and the wrapper is executable.

Restart Firefox after changing native-messaging files or proxy settings. See [Architecture](docs/architecture.md) for the connection flow.

### The installer says a file already exists or differs

This is intentional protection. The installer does not silently replace files that may belong to you or another application.

Inspect the path in the error. Back it up before making any manual changes. Only move a conflicting file out of the way if you understand what it is and want the project version installed.

### The proxy starts the host, but downloads do not reach FDM

A proxy log showing **GetManifest** or **Start** confirms that Firefox reached the proxy's manifest lookup or host-launch path. It does **not** prove that a download was transferred successfully.

Check the extension, FDM itself, and the proxy/host logs. Avoid sharing private download URLs, cookies, credentials, or tokens when asking for help.

### FDM updates and the integration stops working

The wrapper currently expects FDM's bundled native host at:

~~~text
/app/extra/opt/freedownloadmanager/wenativehost
~~~

An FDM update may change that path. Check the contents of the updated Flatpak before changing the wrapper; do not guess a replacement path.

### An fdm-add: link is rejected

The helper accepts only **HTTP, HTTPS, FTP, and magnet** links. It rejects unsupported schemes, whitespace, and control characters. Also check that your desktop environment recognises the **FDM Add** link handler.

The current helper launches the stable **x86_64** FDM Flatpak command and sets **QT_QPA_PLATFORM=wayland**. Other architectures and display-server setups have not been verified.

## Testing status

The reference Bazzite setup was inspected with:

| Component | Inspected version |
|---|---:|
| FDM Flatpak — org.freedownloadmanager.Manager | 6.36.0.7128 |
| Firefox Flatpak — org.mozilla.firefox | 161.0 |
| Official FDM Firefox extension | 3.3.13 |

The proxy returned the expected manifest and its logs showed requests to find and start the FDM host. This verifies the **manifest lookup and host-launch path only**.

The following behaviours have **not** yet been confirmed end to end:

- A normal Firefox download completing through FDM
- POST-based downloads
- Duplicate-submission behaviour
- Recovery after FDM is closed and reopened
- Reconnection after restarting Firefox

These versions describe the inspected reference setup, not a guarantee for every distribution or future release.

### Run the automated tests

Contributors can run:

~~~sh
sh ./tests/test.sh
~~~

The tests use temporary home directories and a fake Flatpak command. They check shell syntax, generated files, installer safety checks, and install/uninstall behaviour. They do not launch the real FDM application or perform a real download.

Python 3 is required. **desktop-file-validate** is used when available.

## Security and design

- The native-messaging manifest allows only the official FDM extension ID to request this host.
- The wrapper forwards native-messaging arguments to FDM without changing the message stream. Standard output is reserved for protocol messages.
- The fdm-add: helper allows only HTTP, HTTPS, FTP, and magnet schemes, rejects whitespace/control characters, and passes the URL as one argument.
- The installer writes only under your home directory and does not require elevated privileges.
- This project does not install FDM, configure the host proxy, or broaden Firefox's Flatpak permissions.

For more detail, see [Architecture](docs/architecture.md), [Security notes](docs/security.md), and the sanitized reference snapshots in **reference/original/**.

FDM is proprietary software. This project does not include, modify, or redistribute FDM and is not affiliated with its publisher.

## Reporting a problem

Please include:

- Your Linux distribution and version
- Whether Firefox and FDM are Flatpaks
- Firefox, FDM, and FDM extension versions
- The exact error message and relevant proxy logs

Do not include private download URLs, authentication tokens, cookies, passwords, or other sensitive information.
