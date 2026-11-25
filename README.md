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

**The FDM integration installer does not** install FDM, Firefox, the Firefox extension, or the host proxy. It writes only to your home folder and does not require administrator access. The separate proxy setup above installs a host package and adds a user-scoped D-Bus permission for Firefox.

## Before you install

You need all of the following:

- Linux with Flatpak.
- FDM installed as the Flatpak **org.freedownloadmanager.Manager**.
- Firefox **157 or newer**, installed as the Flatpak **org.mozilla.firefox**.
- The official [FDM extension for Firefox](https://addons.mozilla.org/firefox/addon/free-download-manager-addon/), installed and enabled.
- The host-side **xdg-native-messaging-proxy**, installed and configured as described below so Firefox can reach the **org.freedesktop.NativeMessagingProxy** D-Bus service.

You can check that FDM and Firefox are installed by opening a terminal and running:

~~~sh
flatpak info org.freedownloadmanager.Manager
flatpak info org.mozilla.firefox
~~~

Each command should show information about the app. If either says the application is not installed, install it through your software centre or Flatpak before continuing.

**Not sure whether the proxy is installed?** Complete the one-time setup in [Set up the host proxy](#set-up-the-host-proxy) before continuing.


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

### 4. Continue with the FDM integration

The proxy is now configured for Firefox. The package registers a D-Bus-activated user service: it starts automatically when Firefox first contacts it. You do **not** need to enable or start it manually with `systemctl --user`.

Continue with the [FDM integration installation](#install) below. This project's installer adds the FDM-specific manifest and wrapper that the proxy needs to find.

For reference, Mozilla documents the Firefox-side behaviour in its [native-messaging proxy notes](https://firefox-source-docs.mozilla.org/toolkit/components/extensions/webextensions/native-messaging-portal-design.html), and the proxy project documents its [architecture and security considerations](https://github.com/flatpak/xdg-native-messaging-proxy#readme).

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

**This step does not need sudo, an administrator password, or system-wide changes.** (The separate host-proxy setup above may require administrator authorization.)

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

**Runtime verification:** On the reference Bazzite setup, direct GET downloads were received and completed by FDM, duplicate submissions were detected, and downloads still worked after restarting FDM while Firefox remained open. POST-based downloads have known upstream reliability limitations; read [Testing status](#testing-status) and [POST limitations](docs/runtime-verification.md#post-limitations) before relying on them.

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

For a read-only check of the prerequisites and installed integration files, run `sh ./scripts/fdm-doctor.sh` from the project folder. See [Doctor script](docs/doctor.md) for the checks and how to interpret warnings.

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

### GET downloads work, but POST-based downloads behave strangely

POST interception has a known limitation in the tested FDM extension/FDM combination. The extension reconstructs form data and FDM may repeat the POST when splitting a download. See [POST limitations](docs/runtime-verification.md#post-limitations). For affected sites, disable interception for that site using the extension's **“Don't catch downloads from this site”** option so Firefox handles the download.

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
| Host proxy | xdg-native-messaging-proxy |

**Verified successfully:**

- Firefox's native-messaging proxy resolves the FDM manifest and starts the bundled `wenativehost`.
- A direct GET attachment of approximately 2 MiB was intercepted and completed in FDM.
- Two rapid clicks on the same URL were recognised as a duplicate. FDM showed its existing-download prompt; after it timed out, the second submission was aborted and only one completed entry remained.
- FDM was restarted while Firefox and the native-messaging host stayed open. A subsequent GET download was received by the restarted FDM process and completed.

**Known limitation: POST downloads are not reliable.** The installed extension 3.3.13 reconstructs URL-encoded form data from `requestBody.formData`, but the reconstructed body in our test contained extra leading and trailing ampersands. FDM then repeated the POST when creating a second download segment with a `Range` header. The test server correctly ignored `Range` on POST and returned HTTP 200; FDM logged an error for that redundant segment, although its first segment completed the whole file. Raw request bodies are not handled by the inspected extension code, so JSON and other non-form POST bodies must not be assumed to work. See [the detailed runtime report](docs/runtime-verification.md#post-limitations).

For sites where a POST action must not be repeated, use the extension's **“Don't catch downloads from this site”** option and let Firefox handle that site's downloads directly. Do not rely on intercepted POST downloads for actions where replaying the request could have side effects.

The results above apply to the exact versions tested. They are not a guarantee for every Linux distribution, extension release, FDM release, or website. The automated repository tests cover installer behaviour; they do not exercise FDM's proprietary extension or download engine.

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
- The fdm-add: helper allows only HTTP, HTTPS, FTP, and magnet schemes, rejects whitespace/control characters, passes the URL as one argument, and requests a five-second timeout for rejection notifications (where supported by the desktop notification service).
- The installer writes only under your home folder and does not require elevated privileges.
- The host-side proxy is security-sensitive. Its D-Bus access can expose host native-messaging services to the browser. Read the [proxy security notes](https://github.com/flatpak/xdg-native-messaging-proxy); this project does not configure the proxy or broaden Firefox's permissions.

FDM is proprietary software. This project does not include, modify, or redistribute FDM and is not affiliated with its publisher.

## Reporting a problem

Please include:

- Your Linux distribution and version
- Whether Firefox and FDM are Flatpaks
- Firefox, FDM, and FDM extension versions
- The exact error message and relevant proxy logs
- Whether the download was a GET or POST, whether it used an HTML form, and whether it completed in Firefox or FDM

Never include private download URLs, authentication tokens, cookies, passwords, or other sensitive information.
