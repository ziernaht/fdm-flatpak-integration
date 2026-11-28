# FDM Flatpak integration

Connect the official Free Download Manager (FDM) Firefox extension to FDM when both applications are installed as Flatpaks on Linux.

**Tested reference platform:** Bazzite. Other distributions may work, but they have not been verified.

> [!IMPORTANT]
> **One separate, one-time setup is required before installing this project:** the host-side **xdg-native-messaging-proxy** must be installed, and Firefox Flatpak must be configured to use it. Follow [Set up the host proxy](#set-up-the-host-proxy) below. The FDM installer does not install the proxy.

## What this project does

Firefox normally asks an external program to handle downloads through a feature called *native messaging*. Flatpak isolates applications, so Firefox needs a host-side proxy to reach FDM's native-messaging program.

This project installs the small FDM-specific bridge that connects those existing pieces:

1. The official FDM extension runs in Firefox.
2. Firefox reaches the host's xdg-native-messaging-proxy.
3. The proxy starts the FDM wrapper installed by this project.
4. The wrapper starts the native-messaging program included with the FDM Flatpak.

The installer adds only the FDM-specific bridge files in your home folder. It does not install FDM, Firefox, the Firefox extension, or the host proxy.

## Before you install

You need all of the following:

- Linux with Flatpak.
- FDM installed as the Flatpak **org.freedownloadmanager.Manager**.
- Firefox **157 or newer**, installed as the Flatpak **org.mozilla.firefox**.
- The official [FDM extension for Firefox](https://addons.mozilla.org/firefox/addon/free-download-manager-addon/), installed and enabled.

You can check that FDM and Firefox are installed by opening a terminal and running:

~~~sh
flatpak info org.freedownloadmanager.Manager
flatpak info org.mozilla.firefox
~~~

Each command should show information about the app. If either says the application is not installed, install it through your software centre or Flatpak before continuing.

## Quick start

1. **Install the host proxy** on your Linux system. Follow [Set up the host proxy](#set-up-the-host-proxy); the proxy must be installed outside Flatpak.
2. **Grant Firefox the D-Bus permission** for your user:
   `flatpak override --user --talk-name=org.freedesktop.NativeMessagingProxy org.mozilla.firefox`
3. **Enable the Firefox preference** `widget.use-xdg-desktop-portal.native-messaging-proxy` by setting it to `2` in `about:config`, then restart Firefox.
4. **Install the FDM bridge:** download/extract the project, run `sh ./install.sh` to preview, then `sh ./install.sh --apply` after reviewing the preview. Detailed steps are in [Install](#install).
5. **Verify the setup** with `sh ./scripts/fdm-doctor.sh`. Review any warnings as well as failures; see [Doctor script](docs/doctor.md).

Read the [security warning in Set up the host proxy](#set-up-the-host-proxy) before granting the permission.

## Set up the host proxy

This setup is separate from the FDM integration installer. Install the host package once per system. The Firefox permission and preference are per Linux user, so repeat steps 2–3 for each account that uses Firefox. If you have already installed **xdg-native-messaging-proxy**, granted Firefox the D-Bus permission below, and set the Firefox preference to **2**, skip to [Install](#install).

> [!WARNING]
> **This weakens Firefox's sandbox boundary.** The proxy can let Firefox start host-side native-messaging programs, not just FDM. Those programs run outside Firefox's Flatpak sandbox, and an unsafe host can potentially perform actions on your Linux account. The upstream project explicitly warns that exposing native-messaging hosts this way is potentially insecure. Read its [security warning](https://github.com/flatpak/xdg-native-messaging-proxy) and only continue if you accept this risk. Do **not** grant Firefox broad filesystem access or unrestricted D-Bus access as a workaround.

### 1. Install the proxy on the Linux host

Install the package on the host operating system, **not inside a Flatpak or Distrobox container**.

**Bazzite, Fedora Silverblue, or another Fedora Atomic desktop**

First check whether it is already installed:

~~~sh
rpm -q xdg-native-messaging-proxy
~~~

If the command says the package is not installed, search for and install the Fedora package:

~~~sh
rpm-ostree search xdg-native-messaging-proxy
rpm-ostree install xdg-native-messaging-proxy
~~~

When the new deployment has been created, **restart your computer** to apply it. This adds a package to your host operating-system image; it is not an ordinary Flatpak install. Bazzite warns that layered packages can complicate system upgrades, so read its [package-layering guidance](https://docs.bazzite.gg/Installing_and_Managing_Software/rpm-ostree/) before proceeding. The proxy must run on the host, so installing it inside Distrobox is not a substitute. If the package cannot be found for your release, do not download a random build; check your distribution's package guidance.

After the reboot, confirm that the package is installed:

~~~sh
rpm -q xdg-native-messaging-proxy
~~~

**Fedora Workstation (Fedora 44 or newer releases that provide the package)**

The package is available in the Fedora 44 and 45 repositories. Check that your release provides it, then install it from Fedora's repositories:

~~~sh
sudo dnf install xdg-native-messaging-proxy
~~~

The package is listed in [Fedora Packages](https://packages.fedoraproject.org/pkgs/xdg-native-messaging-proxy/xdg-native-messaging-proxy/). Other Linux distributions may package it differently; use your distribution's package and service instructions, or consult the [upstream project](https://github.com/flatpak/xdg-native-messaging-proxy).

### 2. Allow Firefox to contact the proxy

Open a terminal and run:

~~~sh
flatpak override --user --talk-name=org.freedesktop.NativeMessagingProxy org.mozilla.firefox
~~~

This adds the specific D-Bus permission for the **Firefox Flatpak only**, for your user. It does not grant general filesystem access. To inspect the user-level overrides, run:

~~~sh
flatpak override --user --show org.mozilla.firefox
~~~

The output should include these lines:

~~~ini
[Session Bus Policy]
org.freedesktop.NativeMessagingProxy=talk
~~~

You do not need to copy the FDM manifest into Firefox's sandbox; Firefox asks the host proxy for the manifest.

### 3. Enable proxy support in Firefox

This requires Firefox **157 or newer**.

1. Open Firefox.
2. Enter `about:config` in the address bar and press Enter.
3. Accept the warning if Firefox displays one.
4. Search for `widget.use-xdg-desktop-portal.native-messaging-proxy`.
5. Set the preference to the number **2**. This enables automatic detection of the proxy.
6. Close Firefox completely and open it again.

Do not change the similarly named `native-messaging` preference; the setting above specifically enables the **native-messaging-proxy** backend.

The proxy is D-Bus-activated and starts on demand when Firefox first contacts it. You do not need to enable or start it manually with `systemctl --user`. Mozilla documents the Firefox-side behaviour in its [native-messaging proxy notes](https://firefox-source-docs.mozilla.org/toolkit/components/extensions/webextensions/native-messaging-portal-design.html), and the proxy project documents its [architecture and security considerations](https://github.com/flatpak/xdg-native-messaging-proxy#readme).

## Install

The easiest download method is the ZIP file. You do not need Git.

### 1. Download and open the project folder

> **Repository access:** This repository is currently private. Only GitHub accounts with access can download the ZIP or clone it. To share the project with others, invite them or change the repository visibility to public in GitHub Settings.

1. On the GitHub repository page, select **Code → Download ZIP**.
2. Extract the ZIP file.
3. Open the extracted **fdm-flatpak-integration-main** folder. GitHub includes the branch name in the ZIP folder; for the `main` branch, the folder is normally named `fdm-flatpak-integration-main`.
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

Read the output. If you see an error about a file already existing, a symlink, or an unsafe path, stop and inspect that location. The preview lists every problem it finds at once. The installer will not overwrite a file it did not install or follow a symlink.

### 3. Install

Only after the preview looks right, run:

~~~sh
sh ./install.sh --apply
~~~

The installer first checks that Flatpak and the FDM Flatpak are present, and that FDM contains the native-host program this integration needs. It then creates the files listed below in your home folder.

**This step does not need sudo, an administrator password, or system-wide changes.** (The separate host-proxy setup above may require administrator authorization.)

| File created | Purpose |
|---|---|
| **~/fdm-native-host-wrapper.sh** | Starts FDM's bundled native-messaging program |
| **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json** | Tells the proxy where the wrapper is and which extension may use it |
| **~/.local/bin/fdm-add** | Handles supported fdm-add: links |
| **~/.local/share/applications/fdm-add.desktop** | Makes the optional FDM Add link handler available to the desktop |

The installer is cautious:

- Files that already match the project are left unchanged.
- Files that match an earlier version shipped by this project are upgraded in place.
- Files with any other contents are never overwritten.
- Symlink destinations and symlinked folders inside your home folder (including a symlinked home folder itself) are rejected. System symlinks above your home folder, such as `/home → /var/home` on Fedora Atomic desktops, are allowed.
- All four destinations are checked before the installer starts writing, and every problem is reported in one run.
- Home folder paths may contain non-ASCII characters (UTF-8); control characters such as newlines are rejected.

The installer does not verify Firefox, the official extension, or the host-proxy configuration. Run the doctor step below for the checks it can perform.

### Upgrade

Download or pull the new version, then run the same two steps: `sh ./install.sh` to preview (it lists files it will upgrade as `upgrade older project version`), then `sh ./install.sh --apply`.

### 4. Verify the setup with the doctor

Run this from the project folder:

~~~sh
sh ./scripts/fdm-doctor.sh
~~~

The doctor is read-only. It checks the Flatpak applications, FDM's bundled native host, Firefox version and D-Bus permission, the host proxy package, the Firefox preference where it can identify the profile, and the installed manifest and wrapper. A nonzero exit status means a required check failed. Review warnings manually; the script cannot verify that the official extension is installed or perform a real download. See [Doctor script](docs/doctor.md) for the checks and their limitations.

### 5. Restart Firefox and test

Close Firefox completely, then open it again.

Try a direct HTTP or HTTPS download link from a website you trust. The expected behaviour is for the FDM extension to pass the download to FDM.

Direct GET interception was verified in the reference environment. See [Testing status](#testing-status) for the version scope and the POST warning, and the [runtime verification report](docs/runtime-verification.md) for test evidence.

### About the optional FDM Add link handler

The installer also places a desktop entry for the separate **fdm-add:** link handler. This is unrelated to Firefox's normal download interception.

The desktop entry uses `NoDisplay=true`, so some default-application settings panels may hide it. To register it explicitly for your user, run:

~~~sh
xdg-mime default fdm-add.desktop x-scheme-handler/fdm-add
~~~

The installer does not set this default automatically. This helper accepts HTTP, HTTPS, and FTP links with a host, and magnet links of the form `magnet:?…`; scheme names are matched case-insensitively. It rejects other schemes, links without a host, and links containing whitespace or control characters.

The helper launches the stable FDM Flatpak branch for your system's default architecture. In a Wayland session (when `WAYLAND_DISPLAY` is set) it sets **QT_QPA_PLATFORM=wayland**; otherwise Qt chooses the display backend itself. Only Wayland on x86_64 has been verified.

### Optional: shorter FDM notifications

FDM can keep its notifications on screen for a long time. An optional systemd user service closes them after 5 seconds; see [Notification watcher](docs/notification-watcher.md). It is not installed by `install.sh`.

## Uninstall

Open a terminal in the project folder and run:

~~~sh
sh ./install.sh --uninstall
~~~

The uninstaller removes only files that match the current version, or an earlier version, generated by this project. If you edited an installed file, it leaves that file untouched.

Uninstalling does not remove FDM, Firefox, the FDM extension, or xdg-native-messaging-proxy. It does not change Firefox's Flatpak permissions or reset your desktop's default-application choices.

### Undo the separate Firefox proxy setup

The following steps are separate from the FDM integration uninstaller:

1. Block Firefox from contacting the proxy by adding a user-level deny override:

   ~~~sh
   flatpak override --user --no-talk-name=org.freedesktop.NativeMessagingProxy org.mozilla.firefox
   ~~~

   This explicitly denies the proxy's session-bus name for Firefox without resetting its other Flatpak overrides.

2. In Firefox, open `about:config`, search for `widget.use-xdg-desktop-portal.native-messaging-proxy`, and use the preference's **Reset** control to restore its default value. Restart Firefox.

3. **Optional:** If you installed the proxy package only for this integration and no other application depends on it, remove it. On Bazzite/Fedora Atomic, run `rpm-ostree uninstall xdg-native-messaging-proxy` and reboot to apply the deployment. On Fedora Workstation, run `sudo dnf remove xdg-native-messaging-proxy`.

To see the installer's command options:

~~~sh
sh ./install.sh --help
~~~

## Troubleshooting

### Firefox says the FDM native host is missing

Run `sh ./scripts/fdm-doctor.sh` as described in [Verify the setup with the doctor](#4-verify-the-setup-with-the-doctor); see [Doctor script](docs/doctor.md) for how to interpret its results.

Check these items:

1. FDM and Firefox are installed as Flatpaks with the app IDs listed above.
2. The official FDM extension is installed and enabled in Firefox.
3. The host-side xdg-native-messaging-proxy package is installed. It starts on demand through D-Bus; it does not need to remain manually started.
4. Firefox is configured to use the proxy and can talk to **org.freedesktop.NativeMessagingProxy**.
5. The manifest exists at **~/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json**.
6. The wrapper path recorded in that manifest exists and the wrapper is executable.

After changing native-messaging files or proxy settings, close Firefox completely and reopen it. See [Architecture](docs/architecture.md) for the technical connection flow.

### The installer says a file already exists or differs

This is a safety check, not an invitation to force the installation. The installer will not replace a file that may belong to you or another application. Earlier versions shipped by this project are recognised and upgraded automatically, so this message means the file was edited or comes from somewhere else.

Read the path in the error. Back it up before making any manual changes. Only move a conflicting file out of the way if you understand what it is and want the project version installed.

### GET downloads work, but POST-based downloads behave strangely

POST interception may send the same request more than once. For affected sites, disable interception using the extension's **“Don't catch downloads from this site”** option so Firefox handles the download. See the [detailed POST analysis](docs/runtime-verification.md#post-limitations).

### The proxy starts the host, but downloads do not reach FDM

A proxy log showing **GetManifest** or **Start** confirms that Firefox reached the proxy's manifest lookup or host-launch path. It does **not**, by itself, confirm that a download was transferred successfully.

Check the extension, FDM itself, and the proxy/host logs. Do not share private download URLs, cookies, credentials, or tokens when asking for help.

### FDM updates and the integration stops working

The wrapper currently expects FDM's bundled native host at:

~~~text
/app/extra/opt/freedownloadmanager/wenativehost
~~~

An FDM update may change this path. Check the contents of the updated Flatpak before changing the wrapper; do not guess a replacement path.

## Testing status

The reference Bazzite setup was tested on **25 November 2026**:

| Component | Tested version |
|---|---:|
| FDM Flatpak — org.freedownloadmanager.Manager | 6.36.0.7128 |
| Firefox Flatpak — org.mozilla.firefox | 161.0 |
| Official FDM Firefox extension | 3.3.13 |
| Host proxy — xdg-native-messaging-proxy | 0.1.0-1.fc44 (Fedora 44 RPM) |

**Confirmed:** native-host lookup/launch and direct GET downloads. Detailed test cases, evidence, and scope are in the [runtime verification report](docs/runtime-verification.md).

**POST warning:** POST interception is unreliable in the tested FDM extension/FDM combination and may send the same request more than once. Do not use interception for requests with side effects or where a submission must happen only once. Exclude affected sites with the extension's **“Don't catch downloads from this site”** option and let Firefox handle those downloads. Raw JSON and multipart POST bodies have not been verified. See [POST limitations](docs/runtime-verification.md#post-limitations).

These results apply only to the listed versions and tested environment. The automated repository tests cover installer behaviour; they do not exercise FDM's proprietary extension or download engine.

### Run the automated tests

Contributors can run:

~~~sh
sh ./tests/test.sh
sh ./tests/test-doctor.sh
sh ./tests/test-notify-close.sh
~~~

| Test | Covers |
|---|---|
| `tests/test.sh` | Shell syntax, generated files, installer safety checks, upgrades, install/uninstall, and the `fdm-add` link validation (with a fake Flatpak) |
| `tests/test-doctor.sh` | Every doctor check, using fake `flatpak`, `rpm` and `dpkg` commands and a temporary home folder |
| `tests/test-notify-close.sh` | The notification watcher on a private D-Bus session bus against a fake notification server; skipped without `dbus-run-session`, `gdbus` and PyGObject (set `PYTHON` to choose the interpreter) |

The tests use temporary home folders. They do not launch the real FDM application or perform a real download.

Python 3 is required. **desktop-file-validate** is used when available.

## Security and design

- The native-messaging manifest allows only the official FDM extension ID to request this host.
- The wrapper forwards native-messaging arguments to FDM without changing the message stream. Standard output is reserved for protocol messages.
- The fdm-add: helper allows only HTTP, HTTPS, FTP (each with a host), and magnet links, rejects whitespace/control characters, passes the URL as one argument, and requests a five-second timeout for rejection notifications (where supported by the desktop notification service).
- The installer writes only under your home folder and does not require elevated privileges.
- The host-side proxy is security-sensitive. Its D-Bus access can expose host native-messaging services to the browser. Read the [proxy security notes](https://github.com/flatpak/xdg-native-messaging-proxy) and the warning in [Set up the host proxy](#set-up-the-host-proxy). The installer does not configure the proxy or change Firefox's permissions.
- Read the repository's [security policy](SECURITY.md) for private vulnerability reporting and its [security notes](docs/security.md) for implementation details.

FDM is proprietary software. This project does not include, modify, or redistribute FDM and is not affiliated with its publisher.

## Reporting a problem

Please include:

- Your Linux distribution and version
- Whether Firefox and FDM are Flatpaks
- Firefox, FDM, and FDM extension versions
- The exact error message and relevant proxy logs
- Whether the download was a GET or POST, whether it used an HTML form, and whether it completed in Firefox or FDM

Never include private download URLs, authentication tokens, cookies, passwords, or other sensitive information.
