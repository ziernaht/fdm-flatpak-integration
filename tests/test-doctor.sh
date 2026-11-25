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
    [ "$2" = org.mozilla.firefox ] && printf '          ID: org.mozilla.firefox\n     Version: %s\n' "${FAKE_FF_VERSION:-161.0}"
    exit 0 ;;
  override) printf '[Session Bus Policy]\norg.freedesktop.NativeMessagingProxy=talk\n'; exit 0 ;;
  run) exit 0 ;;
  *) exit 99 ;;
esac
EOF
cat > "$tmp/bin/rpm" <<'EOF'
#!/bin/sh
exit 0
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
profile="$home/.var/app/org.mozilla.firefox/.mozilla/firefox/test.default"
mkdir -p "$profile"
printf 'user_pref("widget.use-xdg-desktop-portal.native-messaging-proxy", 2);\n' > "$profile/prefs.js"

# Fully configured: exits 0 with no failures.
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/good.out"
grep -F '0 failure(s)' "$tmp/good.out" >/dev/null
if grep -F '[FAIL]' "$tmp/good.out" >/dev/null; then
  echo 'doctor reported a failure for a good setup' >&2
  exit 1
fi

# Missing preference is only a warning.
rm "$profile/prefs.js"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" > "$tmp/nopref.out"
grep -F '[WARN]' "$tmp/nopref.out" >/dev/null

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

# The doctor is read-only.
before=$(find "$home" | sort)
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/scripts/fdm-doctor.sh" >/dev/null 2>&1 || true
after=$(find "$home" | sort)
test "$before" = "$after"

# Unknown options are rejected.
if sh "$root/scripts/fdm-doctor.sh" --bogus >/dev/null 2>&1; then
  echo 'doctor accepted an unknown option' >&2
  exit 1
fi

echo 'All doctor tests passed.'
