#!/bin/sh
# Tests for scripts/fdm-doctor.sh using a fake flatpak/rpm and a temporary HOME.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/fdm-doctor-test.XXXXXX")
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

sh -n "$root/scripts/fdm-doctor.sh"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/flatpak" <<'EOF'
#!/bin/sh
[ -n "${FAKE_CALL_LOG:-}" ] && printf '%s\n' "$*" >> "$FAKE_CALL_LOG"
# Real flatpak translates its labels; the doctor must ask for LC_ALL=C.
version_label=Version
[ "${LC_ALL:-}" = C ] || version_label=Versión
case "$1" in
  info)
    if [ "$2" = --show-permissions ]; then
      # This fake represents the merged output from Flatpak's permission query.
      case "${FAKE_PERMISSION_STATE:-system}" in
        system|user|both)
          printf '[Session Bus Policy]\norg.freedesktop.NativeMessagingProxy=talk\n' ;;
        own)
          printf '[Session Bus Policy]\norg.freedesktop.NativeMessagingProxy=own\n' ;;
        system-bus)
          printf '[System Bus Policy]\norg.freedesktop.NativeMessagingProxy=talk\n' ;;
        error)
          exit 1 ;;
        blocked|none)
          printf '[Session Bus Policy]\n' ;;
        *) exit 98 ;;
      esac
      exit 0
    fi
    [ "${FAKE_NO_FDM:-}" = 1 ] && [ "$2" = org.freedownloadmanager.Manager ] && exit 1
    [ "${FAKE_NO_FIREFOX:-}" = 1 ] && [ "$2" = org.mozilla.firefox ] && exit 1
    [ "$2" = org.mozilla.firefox ] && printf '          ID: org.mozilla.firefox\n     %s: %s\n' "$version_label" "${FAKE_FF_VERSION:-161.0}"
    exit 0 ;;
  run) [ "${FAKE_NO_HOST:-}" != 1 ]; exit $? ;;
  *) exit 99 ;;
esac
EOF
cat > "$tmp/bin/rpm" <<'EOF'
#!/bin/sh
[ "${FAKE_NO_PROXY:-}" != 1 ] && [ "${FAKE_RPM_EMPTY:-}" != 1 ]
EOF
chmod +x "$tmp/bin/flatpak" "$tmp/bin/rpm"
# A second PATH entry with dpkg, for hosts where rpm exists but is not the
# system package manager.
mkdir -p "$tmp/dpkg-bin" "$tmp/pacman-bin" "$tmp/empty-share" "$tmp/service-share/dbus-1/services"
cat > "$tmp/dpkg-bin/dpkg" <<'EOF'
#!/bin/sh
[ "${FAKE_NO_PROXY:-}" != 1 ]
EOF
cat > "$tmp/pacman-bin/pacman" <<'EOF'
#!/bin/sh
[ "${FAKE_NO_PROXY:-}" != 1 ]
EOF
chmod +x "$tmp/dpkg-bin/dpkg" "$tmp/pacman-bin/pacman"
touch "$tmp/service-share/dbus-1/services/org.freedesktop.NativeMessagingProxy.service"

home="$tmp/home"
mkdir -p "$home"
mkdir -p "$home/.mozilla/native-messaging-hosts" "$home/.local/bin" "$home/.local/share/applications"
printf '#!/bin/sh\nexit 0\n' > "$home/fdm-native-host-wrapper.sh"
printf '#!/bin/sh\nexit 0\n' > "$home/.local/bin/fdm-add"
chmod +x "$home/fdm-native-host-wrapper.sh" "$home/.local/bin/fdm-add"
cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<EOF
{
  "name": "org.freedownloadmanager.fdm5.cnh",
  "description": "Free Download Manager native messaging host",
  "path": "$home/fdm-native-host-wrapper.sh",
  "type": "stdio",
  "allowed_extensions": ["fdm_ffext2@freedownloadmanager.org"]
}
EOF
profile_root="$home/.var/app/org.mozilla.firefox/config/mozilla/firefox"
legacy_profile="$profile_root/legacy.default"
profile="$profile_root/test.default-release"
unused_profile="$profile_root/unused.profile"
mkdir -p "$legacy_profile" "$profile" "$unused_profile"
cat > "$profile_root/profiles.ini" <<'EOF'
[General]
Version=2

[Profile0]
Name=legacy-default
IsRelative=1
Path=legacy.default
Default=1

[Profile1]
Name=flatpak-install-default
IsRelative=1
Path=test.default-release

[Profile2]
Name=unused
IsRelative=1
Path=unused.profile

[InstallCF146F38BCAB2D21]
Default=test.default-release
Locked=1
EOF
# The legacy default and an unused profile both have the preference, but the
# installation-specific default deliberately does not.
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$legacy_profile/prefs.js"
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$unused_profile/prefs.js"
printf 'user_pref("some.other.preference", 1);\n' > "$profile/prefs.js"

# Fully configured: exits 0 with no failures.
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/good.out"
grep -F '0 failure(s)' "$tmp/good.out" >/dev/null
if grep -F '[FAIL]' "$tmp/good.out" >/dev/null; then
  echo 'doctor reported a failure for a good setup' >&2
  exit 1
fi

# Both system-only and user-only grants appear in the effective permission output.
HOME="$home" PATH="$tmp/bin:$PATH" FAKE_PERMISSION_STATE=user sh "$root/scripts/fdm-doctor.sh" > "$tmp/userpermission.out"
grep -F 'Firefox may talk to org.freedesktop.NativeMessagingProxy' "$tmp/userpermission.out" >/dev/null

# A user-level block must override a system-level grant in the effective output.
if HOME="$home" PATH="$tmp/bin:$PATH" FAKE_PERMISSION_STATE=blocked sh "$root/scripts/fdm-doctor.sh" > "$tmp/blockedpermission.out"; then
  echo 'doctor accepted a user-level block of the D-Bus permission' >&2
  exit 1
fi
grep -F 'lacks the D-Bus permission' "$tmp/blockedpermission.out" >/dev/null

# An FDM update that removes or moves the native host must be reported.
if HOME="$home" PATH="$tmp/bin:$PATH" FAKE_NO_HOST=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/nohost.out"; then
  echo 'doctor accepted a missing FDM native host' >&2
  exit 1
fi
grep -F 'native host missing' "$tmp/nohost.out" >/dev/null

# Missing host proxy package must be reported.
if HOME="$home" PATH="$tmp/bin:$PATH" FAKE_NO_PROXY=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/noproxy.out"; then
  echo 'doctor accepted a missing host proxy package' >&2
  exit 1
fi
grep -F 'xdg-native-messaging-proxy is not installed' "$tmp/noproxy.out" >/dev/null

# The [Install...] default must win over ProfileN Default=1 and unused profiles.
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/install-default.out"
grep -F 'could not confirm widget.use-xdg-desktop-portal.native-messaging-proxy is 2 in the default Firefox profile' "$tmp/install-default.out" >/dev/null
if grep -F 'Firefox preference widget.use-xdg-desktop-portal.native-messaging-proxy is set to 2' "$tmp/install-default.out" >/dev/null; then
  echo 'doctor read the legacy or unused profile instead of the install default' >&2
  exit 1
fi

# Once the installation-specific default is configured, it should report OK.
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$profile/prefs.js"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/install-default-ok.out"
grep -F 'Firefox preference widget.use-xdg-desktop-portal.native-messaging-proxy is set to 2 in the default profile' "$tmp/install-default-ok.out" >/dev/null

# A legacy profiles.ini without any [Install...] sections still uses Default=1.
cp "$profile_root/profiles.ini" "$tmp/profiles-with-install.ini"
cat > "$profile_root/profiles.ini" <<'EOF'
[General]
Version=2

[Profile0]
Name=legacy-default
IsRelative=1
Path=legacy.default
Default=1

[Profile1]
Name=flatpak-install-default
IsRelative=1
Path=test.default-release
EOF
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/legacy-default.out"
grep -F 'Firefox preference widget.use-xdg-desktop-portal.native-messaging-proxy is set to 2 in the default profile' "$tmp/legacy-default.out" >/dev/null

# Multiple installation sections are ambiguous, even if only one has Default.
cp "$tmp/profiles-with-install.ini" "$profile_root/profiles.ini"
cat >> "$profile_root/profiles.ini" <<'EOF'

[InstallANOTHERINSTALL]
Locked=1
EOF
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/multiple-install-defaults.out"
grep -F 'multiple Firefox installation sections found' "$tmp/multiple-install-defaults.out" >/dev/null
if grep -F 'Firefox preference widget.use-xdg-desktop-portal.native-messaging-proxy is set to 2' "$tmp/multiple-install-defaults.out" >/dev/null; then
  echo 'doctor guessed between multiple Firefox installation sections' >&2
  exit 1
fi
cp "$tmp/profiles-with-install.ini" "$profile_root/profiles.ini"

# The Firefox version is read with LC_ALL=C, so translated labels do not hide it,
# and Firefox needs only two flatpak queries (info + permissions).
HOME="$home" PATH="$tmp/bin:$PATH" LANG=de_DE.UTF-8 FAKE_CALL_LOG="$tmp/calls" sh "$root/scripts/fdm-doctor.sh" > "$tmp/locale.out"
grep -F 'Firefox 161.0 (need 157 or newer)' "$tmp/locale.out" >/dev/null
test "$(grep -c 'org.mozilla.firefox' "$tmp/calls")" -eq 2

# "own" includes "talk".
HOME="$home" PATH="$tmp/bin:$PATH" FAKE_PERMISSION_STATE=own sh "$root/scripts/fdm-doctor.sh" > "$tmp/own.out"
grep -F 'Firefox may talk to org.freedesktop.NativeMessagingProxy' "$tmp/own.out" >/dev/null

# rpm present but without the package, dpkg has it: not a failure.
HOME="$home" PATH="$tmp/bin:$tmp/dpkg-bin:$PATH" FAKE_RPM_EMPTY=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/dpkg.out"
grep -F '[ OK ]   xdg-native-messaging-proxy installed on the host' "$tmp/dpkg.out" >/dev/null
if HOME="$home" PATH="$tmp/bin:$tmp/dpkg-bin:$PATH" FAKE_NO_PROXY=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/nodpkg.out"; then
  echo 'doctor accepted a proxy package missing from both rpm and dpkg' >&2
  exit 1
fi

# user.js overrides prefs.js, the last assignment in a file wins, and an
# explicit 0 is a failure rather than a warning.
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 0);\n' > "$profile/user.js"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/userjs.out"; then
  echo 'doctor ignored a user.js value of 0 that overrides prefs.js' >&2
  exit 1
fi
grep -F 'is 0 (disabled) in user.js' "$tmp/userjs.out" >/dev/null
rm "$profile/user.js"
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 0);\nuser_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$profile/prefs.js"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/lastwins.out"
grep -F 'is set to 2 in the default profile' "$tmp/lastwins.out" >/dev/null
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 1);\n' > "$profile/prefs.js"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/always.out"
grep -F 'is 1 (always use the proxy)' "$tmp/always.out" >/dev/null
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$profile/prefs.js"

# Old Firefox fails.
if HOME="$home" PATH="$tmp/bin:$PATH" FAKE_FF_VERSION=150.0 sh "$root/scripts/fdm-doctor.sh" > "$tmp/old.out"; then
  echo 'doctor accepted an old Firefox' >&2
  exit 1
fi
grep -F 'too old' "$tmp/old.out" >/dev/null

# Missing FDM fails.
if HOME="$home" PATH="$tmp/bin:$PATH" FAKE_NO_FDM=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/nofdm.out"; then
  echo 'doctor accepted a missing FDM' >&2
  exit 1
fi

# Missing manifest fails.
rm "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/nomanifest.out"; then
  echo 'doctor accepted a missing manifest' >&2
  exit 1
fi
grep -F 'manifest missing' "$tmp/nomanifest.out" >/dev/null

# Restore the manifest and test malformed JSON and an incorrect extension ID.
cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<EOF
{
  "name": "org.freedownloadmanager.fdm5.cnh",
  "description": "Free Download Manager native messaging host",
  "path": "$home/fdm-native-host-wrapper.sh",
  "type": "stdio",
  "allowed_extensions": ["fdm_ffext2@freedownloadmanager.org"]
}
EOF
printf '{not valid json\n' > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/invalidjson.out"; then
  echo 'doctor accepted invalid manifest JSON' >&2
  exit 1
fi
grep -F 'manifest is not valid JSON' "$tmp/invalidjson.out" >/dev/null
if grep -F 'manifest has no wrapper path' "$tmp/invalidjson.out" >/dev/null; then
  echo 'doctor reported a secondary missing-wrapper failure for invalid JSON' >&2
  exit 1
fi

cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<EOF
{
  "name": "org.freedownloadmanager.fdm5.cnh",
  "description": "Free Download Manager native messaging host",
  "path": "$home/fdm-native-host-wrapper.sh",
  "type": "stdio",
  "allowed_extensions": ["wrong-extension@example.invalid"]
}
EOF
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/wrongextension.out"; then
  echo 'doctor accepted a manifest with the wrong extension ID' >&2
  exit 1
fi
grep -F 'manifest does not list the extension' "$tmp/wrongextension.out" >/dev/null

# Restore a valid manifest, then verify the wrapper must be a regular executable file.
cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<EOF
{
  "name": "org.freedownloadmanager.fdm5.cnh",
  "description": "Free Download Manager native messaging host",
  "path": "$home/fdm-native-host-wrapper.sh",
  "type": "stdio",
  "allowed_extensions": ["fdm_ffext2@freedownloadmanager.org"]
}
EOF
rm "$home/fdm-native-host-wrapper.sh"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/missingwrapper.out"; then
  echo 'doctor accepted a missing wrapper' >&2
  exit 1
fi
mkdir "$home/fdm-native-host-wrapper.sh"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/directorywrapper.out"; then
  echo 'doctor accepted a directory as the wrapper' >&2
  exit 1
fi
rmdir "$home/fdm-native-host-wrapper.sh"
printf '#!/bin/sh\nexit 0\n' > "$home/fdm-native-host-wrapper.sh"
chmod 644 "$home/fdm-native-host-wrapper.sh"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/nonexecwrapper.out"; then
  echo 'doctor accepted a non-executable wrapper' >&2
  exit 1
fi
chmod +x "$home/fdm-native-host-wrapper.sh"

# Only [Session Bus Policy] grants count; [System Bus Policy] must fail.
if HOME="$home" PATH="$tmp/bin:$PATH" XDG_DATA_DIRS="$tmp/empty-share" FAKE_PERMISSION_STATE=system-bus sh "$root/scripts/fdm-doctor.sh" > "$tmp/sysbus.out"; then
  echo 'doctor accepted a system-bus grant for NativeMessagingProxy' >&2
  exit 1
fi
grep -F 'lacks the D-Bus permission' "$tmp/sysbus.out" >/dev/null

# A failing permissions query reports the query error, not a missing override.
if HOME="$home" PATH="$tmp/bin:$PATH" XDG_DATA_DIRS="$tmp/empty-share" FAKE_PERMISSION_STATE=error sh "$root/scripts/fdm-doctor.sh" > "$tmp/permerr.out"; then
  echo 'doctor ignored a failing --show-permissions query' >&2
  exit 1
fi
grep -F 'could not read Firefox Flatpak permissions' "$tmp/permerr.out" >/dev/null

# Proxy detection succeeds via D-Bus service file or pacman even when rpm fails.
HOME="$home" PATH="$tmp/bin:$PATH" XDG_DATA_DIRS="$tmp/service-share" FAKE_NO_PROXY=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/svcproxy.out"
grep -F '[ OK ]   xdg-native-messaging-proxy installed on the host' "$tmp/svcproxy.out" >/dev/null
HOME="$home" PATH="$tmp/bin:$tmp/pacman-bin:$PATH" XDG_DATA_DIRS="$tmp/empty-share" FAKE_RPM_EMPTY=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/pacman.out"
grep -F '[ OK ]   xdg-native-messaging-proxy installed on the host' "$tmp/pacman.out" >/dev/null

# Isolate FAKE_NO_PROXY from any real host D-Bus service file.
if HOME="$home" PATH="$tmp/bin:$tmp/pacman-bin:$PATH" XDG_DATA_DIRS="$tmp/empty-share" FAKE_NO_PROXY=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/nopacman.out"; then
  echo 'doctor accepted a proxy missing from service files, rpm, and pacman' >&2
  exit 1
fi

# Manifest schema validation: root object, name/type, list allowed_extensions,
# string path, and absolute path.
printf '[]\n' > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/arrayjson.out"; then
  echo 'doctor accepted a JSON array manifest' >&2
  exit 1
fi
grep -F 'manifest JSON root must be an object' "$tmp/arrayjson.out" >/dev/null

cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<EOF
{"name":"wrong","path":"$home/fdm-native-host-wrapper.sh","type":"stdio","allowed_extensions":["fdm_ffext2@freedownloadmanager.org"]}
EOF
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/wrongname.out"; then
  echo 'doctor accepted a manifest with wrong name' >&2
  exit 1
fi
grep -F 'manifest must have name' "$tmp/wrongname.out" >/dev/null

cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<EOF
{"name":"org.freedownloadmanager.fdm5.cnh","path":"$home/fdm-native-host-wrapper.sh","type":"stdio","allowed_extensions":"fdm_ffext2@freedownloadmanager.org"}
EOF
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/strallow.out"; then
  echo 'doctor accepted a string allowed_extensions' >&2
  exit 1
fi
grep -F 'manifest does not list the extension' "$tmp/strallow.out" >/dev/null

cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<'EOF'
{"name":"org.freedownloadmanager.fdm5.cnh","path":123,"type":"stdio","allowed_extensions":["fdm_ffext2@freedownloadmanager.org"]}
EOF
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/intpath.out"; then
  echo 'doctor accepted a non-string manifest path' >&2
  exit 1
fi
grep -F 'manifest "path" must be a string' "$tmp/intpath.out" >/dev/null

cat > "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" <<'EOF'
{"name":"org.freedownloadmanager.fdm5.cnh","path":"./fdm-native-host-wrapper.sh","type":"stdio","allowed_extensions":["fdm_ffext2@freedownloadmanager.org"]}
EOF
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/relpath.out"; then
  echo 'doctor accepted a relative manifest path' >&2
  exit 1
fi
grep -F 'manifest wrapper path must be absolute' "$tmp/relpath.out" >/dev/null

# Restore valid manifest and verify symlink warnings and normalized HOME output.
cat > "$tmp/real-manifest.json" <<EOF
{
  "name": "org.freedownloadmanager.fdm5.cnh",
  "description": "Free Download Manager native messaging host",
  "path": "$home/fdm-native-host-wrapper.sh",
  "type": "stdio",
  "allowed_extensions": ["fdm_ffext2@freedownloadmanager.org"]
}
EOF
rm -f "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
ln -s "$tmp/real-manifest.json" "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
HOME="$home/" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/symlink.out"
grep -F 'manifest is a symlink:' "$tmp/symlink.out" >/dev/null
if grep -F "$home//" "$tmp/symlink.out" >/dev/null; then
  echo 'doctor left a double slash in HOME paths' >&2
  exit 1
fi
rm "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
cp "$tmp/real-manifest.json" "$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"

# CRLF profiles.ini is parsed cleanly.
printf '[InstallCRLF]\r\nDefault=test.default-release\r\n' > "$profile_root/profiles.ini"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/crlf.out"
grep -F 'is set to 2 in the default profile' "$tmp/crlf.out" >/dev/null
cp "$tmp/profiles-with-install.ini" "$profile_root/profiles.ini"

# fdm-add.desktop presence check.
touch "$home/.local/share/applications/fdm-add.desktop"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/desktop.out"
grep -F '[ OK ]   fdm-add desktop entry present:' "$tmp/desktop.out" >/dev/null

# The doctor is read-only: compare both the paths and the contents.
before=$(find "$home" | sort)
before_contents=$(find "$home" -type f -exec cksum {} \; | sort)
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" >/dev/null 2>&1 || true
after=$(find "$home" | sort)
after_contents=$(find "$home" -type f -exec cksum {} \; | sort)
test "$before" = "$after"
test "$before_contents" = "$after_contents"

# Unknown options are rejected.
if sh "$root/scripts/fdm-doctor.sh" --bogus >/dev/null 2>&1; then
  echo 'doctor accepted an unknown option' >&2
  exit 1
fi

echo 'All doctor tests passed.'
