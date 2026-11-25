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
case "$1" in
  info)
    [ "${FAKE_NO_FDM:-}" = 1 ] && [ "$2" = org.freedownloadmanager.Manager ] && exit 1
    [ "${FAKE_NO_FIREFOX:-}" = 1 ] && [ "$2" = org.mozilla.firefox ] && exit 1
    [ "$2" = org.mozilla.firefox ] && printf '          ID: org.mozilla.firefox\n     Version: %s\n' "${FAKE_FF_VERSION:-161.0}"
    exit 0 ;;
  override)
    # The effective view includes a system-scope grant; the user-only view is empty.
    if [ "$2" = --user ]; then
      printf '[Session Bus Policy]\n'
    elif [ "${FAKE_NO_PERMISSION:-}" != 1 ]; then
      printf '[Session Bus Policy]\norg.freedesktop.NativeMessagingProxy=talk\n'
    else
      printf '[Session Bus Policy]\n'
    fi
    exit 0 ;;
  run) [ "${FAKE_NO_HOST:-}" != 1 ]; exit $? ;;
  *) exit 99 ;;
esac
EOF
cat > "$tmp/bin/rpm" <<'EOF'
#!/bin/sh
[ "${FAKE_NO_PROXY:-}" != 1 ]
EOF
chmod +x "$tmp/bin/flatpak" "$tmp/bin/rpm"

home="$tmp/home"
mkdir -p "$home"
mkdir -p "$home/.mozilla/native-messaging-hosts" "$home/.local/bin"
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
profile="$home/.var/app/org.mozilla.firefox/config/mozilla/firefox/test.default-release"
mkdir -p "$profile"
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$profile/prefs.js"

# Fully configured: exits 0 with no failures.
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/good.out"
grep -F '0 failure(s)' "$tmp/good.out" >/dev/null
if grep -F '[FAIL]' "$tmp/good.out" >/dev/null; then
  echo 'doctor reported a failure for a good setup' >&2
  exit 1
fi

# The doctor must inspect the effective permission, not only user overrides.
if HOME="$home" PATH="$tmp/bin:$PATH" FAKE_NO_PERMISSION=1 sh "$root/scripts/fdm-doctor.sh" > "$tmp/nopermission.out"; then
  echo 'doctor accepted a missing D-Bus permission' >&2
  exit 1
fi
grep -F 'lacks the D-Bus permission' "$tmp/nopermission.out" >/dev/null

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

# Missing preference is only a warning.
printf 'user_pref("some.other.preference", 1);\n' > "$profile/prefs.js"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/nopref.out"
grep -F '[WARN]' "$tmp/nopref.out" >/dev/null
grep -F 'could not confirm widget.use-xdg-desktop-portal.native-messaging-proxy is 2' "$tmp/nopref.out" >/dev/null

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
