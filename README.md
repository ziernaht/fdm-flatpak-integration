# FDM Flatpak integration

Connect the official Free Download Manager (FDM) Firefox extension to FDM when both applications are installed as Flatpaks on Linux.

**Tested reference platform:** Bazzite. Other distributions may work, but they have not been verified.

> [!IMPORTANT]
> **One requirement must already be in place:** Firefox Flatpak must be able to use the host-side **xdg-native-messaging-proxy**. This project does not install or configure that proxy. If you have not set it up, stop here and follow the [proxy project's instructions](https://github.com/flatpak/xdg-native-messaging-proxy) first. The proxy is security-sensitive; read its [security notes](https://github.com/flatpak/xdg-native-messaging-proxy#security).

## What this project does

Firefox normally asks an external program to handle downloads through a feature called *native messaging*. Flatpak isolates applications, so Firefox needs a host-side proxy to reach FDM's native-messaging program.

This project installs the small FDM-specific bridge that connects those existing pieces:

1. The official FDM extension runs in Firefox.
2. Firefox reaches the host's xdg-native-messaging-proxy.
3. The proxy starts the FDM wrapper installed by this project.
4. The wrapper starts the native-messaging program included with the FDM Flatpak.

**This project does not** install FDM, Firefox, the Firefox extension, or the host proxy. It does not change Flatpak permissions or require administrator access.

## Before you install

You need all of the following:

- Linux with Flatpak.
- FDM installed as the Flatpak **org.freedownloadmanager.Manager**.
- Firefox installed as the Flatpak **org.mozilla.firefox**.
- The official [FDM extension for Firefox](https://addons.mozilla.org/firefox/addon/free-download-manager-addon/), installed and enabled.
- The host-side **xdg-native-messaging-proxy**, configured so Firefox Flatpak can reach the **org.freedesktop.NativeMessagingProxy** D-Bus service.

You can check that FDM and Firefox are installed by opening a terminal and running:

~~~sh
flatpak info org.freedownloadmanager.Manager
flatpak info org.mozilla.firefox
~~~

Each command should show information about the app. If either says the application is not installed, install it through your software centre or Flatpak before continuing.

**Not sure whether the proxy is installed?** The installer cannot check or set it up for you. Follow the proxy project's documentation and your distribution's guidance before continuing. Do not work around this requirement by granting Firefox broad filesystem access or unrestricted D-Bus permissions.

## Install

The easiest download method is the ZIP file. You do not need Git.

### 1. Download and open the project folder

1. On the GitHub repository page, select **Code → Download ZIP**.
2. Extract the ZIP file.
3. Open the extracted **fdm-flatpak-integration** folder.
4. Open a terminal in that folder. In many file managers, you can right-click an empty area and choose **Open in Terminal**. The wording varies by desktop.
5. Check that the folder contains **install.sh** and **README.md**.

You can also use Git instead:

~~~sh
git clone https://github.com/ziernaht/fdm-flatpak-integration.git
cd fdm-flatpak-integration
~~~

### 2. Preview what will be installed

In the project folder, run:

~~~sh
sh ./install.sh
~~~

This is a **preview only**. It does not create, change, or remove files. It shows the four locations the installer intends to use.

Read the output. If you see an error about a file already existing, a symlink, or an unsafe path, stop and inspect that location. The installer will not overwrite a different file or follow a symlink.

### 3. Install

Only after the preview looks right, run:

~~~sh
sh ./install.sh --apply
~~~

The installer checks that Flatpak and the FDM Flatpak are present, and that FDM contains the native-host program this integration needs. It then creates the files listed below in your home folder.

**No sudo, administrator password, or system-wide changes are needed.**

| File created | Purpose |
|---|---|
| **~/fdm-native-host-wrapper.sh** | Starts FDM's bundled native-messaging program |
| **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json** | Tells the proxy where the wrapper is and which extension may use it |
| **~/.local/bin/fdm-add** | Handles supported fdm-add: links |
| **~/.local/share/applications/fdm-add.desktop** | Makes the optional FDM Add link handler available to the desktop |

The installer is cautious:

- Files that already match the project are left unchanged.
- Files with different contents are never overwritten.
- Symlink destinations and symlinked parent directories are rejected.
- All four destinations are checked before the installer starts writing.

The installer does **not** check whether Firefox, the FDM extension, or the host proxy is installed and configured. That is why you must check the prerequisites above yourself.

### 4. Restart Firefox and test

Close Firefox completely, then open it again.

Try a direct HTTP or HTTPS download link from a website you trust. The expected behaviour is for the FDM extension to pass the download to FDM.

**Important testing limitation:** A complete download through this integration has not yet been verified. The proxy was seen finding and starting the native host, but that alone does not prove a download succeeds. See [Testing status](#testing-status).

### About the optional FDM Add link handler

The installer also places a desktop entry for the separate **fdm-add:** link handler. This is unrelated to Firefox's normal download interception.

The desktop entry makes the handler available to the desktop environment, but the installer does **not** change your default application or force FDM Add to handle these links. Choose **FDM Add** in your desktop's default-application settings if you specifically want to use fdm-add: links. This helper accepts HTTP, HTTPS, FTP, and magnet links; it rejects unsupported schemes and links containing whitespace or control characters.

The helper currently launches the stable **x86_64** FDM Flatpak command and sets **QT_QPA_PLATFORM=wayland**. Other architectures and display-server setups have not been verified.

## Uninstall

Open a terminal in the project folder and run:

~~~sh
sh ./install.sh --uninstall
~~~

The uninstaller removes only files that still match the versions generated by this project. If you edited an installed file, it leaves that file untouched.

Uninstalling does not remove FDM, Firefox, the FDM extension, or xdg-native-messaging-proxy. It does not change Firefox's Flatpak permissions or reset your desktop's default-application choices.

To see the installer's command options:

~~~sh
sh ./install.sh --help
~~~

## Troubleshooting

### Firefox says the FDM native host is missing

Check these items:

1. FDM and Firefox are installed as Flatpaks with the app IDs listed above.
2. The official FDM extension is installed and enabled in Firefox.
3. The host-side xdg-native-messaging-proxy is installed and running.
4. Firefox is configured to use the proxy and can talk to **org.freedesktop.NativeMessagingProxy**.
5. The manifest exists at **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json**.
6. The wrapper path recorded in that manifest exists and the wrapper is executable.

After changing native-messaging files or proxy settings, close Firefox completely and reopen it. See [Architecture](docs/architecture.md) for the technical connection flow.

### The installer says a file already exists or differs

This is a safety check, not an invitation to force the installation. The installer will not replace a file that may belong to you or another application.

Read the path in the error. Back it up before making any manual changes. Only move a conflicting file out of the way if you understand what it is and want the project version installed.

### The proxy starts the host, but downloads do not reach FDM

A proxy log showing **GetManifest** or **Start** confirms that Firefox reached the proxy's manifest lookup or host-launch path. It does **not** confirm that a download was transferred successfully.

Check the extension, FDM itself, and the proxy/host logs. Do not share private download URLs, cookies, credentials, or tokens when asking for help.

### FDM updates and the integration stops working

The wrapper currently expects FDM's bundled native host at:

~~~text
/app/extra/opt/freedownloadmanager/wenativehost
~~~

An FDM update may change this path. Check the contents of the updated Flatpak before changing the wrapper; do not guess a replacement path.

## Testing status

The reference Bazzite setup was inspected with:

| Component | Inspected version |
|---|---:|
| FDM Flatpak — org.freedownloadmanager.Manager | 6.36.0.7128 |
| Firefox Flatpak — org.mozilla.firefox | 161.0 |
| Official FDM Firefox extension | 3.3.13 |

The proxy returned the expected manifest and its logs showed requests to find and start the FDM host. This confirms the **manifest lookup and host-launch path only**.

These behaviours have **not** been confirmed end to end:

- A normal Firefox download completing through FDM
- POST-based downloads
- Duplicate-submission behaviour
- Recovery after FDM is closed and reopened
- Reconnection after restarting Firefox

The versions above describe the inspected reference setup. They are not a guarantee for every Linux distribution or future release.

### Run the automated tests

Contributors can run:

~~~sh
sh ./tests/test.sh
~~~

The tests use temporary home folders and a fake Flatpak command. They check shell syntax, generated files, installer safety checks, and install/uninstall behaviour. They do not launch the real FDM application or perform a real download.

Python 3 is required. **desktop-file-validate** is used when available.

## Security and design

- The native-messaging manifest allows only the official FDM extension ID to request this host.
- The wrapper forwards native-messaging arguments to FDM without changing the message stream. Standard output is reserved for protocol messages.
- The fdm-add: helper allows only HTTP, HTTPS, FTP, and magnet schemes, rejects whitespace/control characters, and passes the URL as one argument.
- The installer writes only under your home folder and does not require elevated privileges.
- The host-side proxy is security-sensitive. Its D-Bus access can expose host native-messaging services to the browser. Read the [proxy security notes](https://github.com/flatpak/xdg-native-messaging-proxy#security); this project does not configure the proxy or broaden Firefox's permissions.

FDM is proprietary software. This project does not include, modify, or redistribute FDM and is not affiliated with its publisher.

## Reporting a problem

Please include:

- Your Linux distribution and version
- Whether Firefox and FDM are Flatpaks
- Firefox, FDM, and FDM extension versions
- The exact error message and relevant proxy logs

Never include private download URLs, authentication tokens, cookies, passwords, or other sensitive information.
