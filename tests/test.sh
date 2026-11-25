#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/fdm-flatpak-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

sh -n "$root/install.sh" "$root/native-host/fdm-native-host-wrapper.sh" "$root/link-handler/fdm-add"

home="$tmp/home with spaces"
mkdir -p "$home"
HOME="$home" "$root/install.sh" > "$tmp/dry-run"
grep -F "$home/fdm-native-host-wrapper.sh" "$tmp/dry-run" >/dev/null
test ! -e "$home/fdm-native-host-wrapper.sh"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/flatpak" <<'EOF'
#!/bin/sh
case "$1" in info|run) exit 0 ;; *) exit 99 ;; esac
EOF
chmod +x "$tmp/bin/flatpak"
HOME="$home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply

manifest="$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
python3 - "$manifest" "$home/fdm-native-host-wrapper.sh" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
assert data["name"] == "org.freedownloadmanager.fdm5.cnh"
assert data["type"] == "stdio"
assert data["allowed_extensions"] == ["fdm_ffext2@freedownloadmanager.org"]
assert data["path"] == sys.argv[2]
PY
grep -F "Exec=\"$home/.local/bin/fdm-add\" %u" "$home/.local/share/applications/fdm-add.desktop" >/dev/null
test -x "$home/fdm-native-host-wrapper.sh"
test -x "$home/.local/bin/fdm-add"

# Test a temporary copy with its absolute Flatpak launcher redirected to a stub.
# The installed helper is never invoked by tests.
mkdir -p "$tmp/launcher-bin"
cat > "$tmp/launcher-bin/flatpak" <<EOF
#!/bin/sh
printf '%s\\n' called >> '$tmp/launcher.log'
exit 0
EOF
chmod +x "$tmp/launcher-bin/flatpak"
cat > "$tmp/launcher-bin/notify-send" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$tmp/launcher-bin/notify-send"
sed "s|/usr/bin/flatpak|$tmp/launcher-bin/flatpak|" "$root/link-handler/fdm-add" > "$tmp/fdm-add-test"
chmod +x "$tmp/fdm-add-test"
for invalid in 'file:///tmp/not-a-download' 'https://example.invalid/a b'; do
  if PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" "$invalid" >/dev/null 2>&1; then
    echo "invalid URL unexpectedly accepted: $invalid" >&2
    exit 1
  fi
  test ! -e "$tmp/launcher.log"
done

# Re-run is idempotent, while a modified destination is protected.
HOME="$home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply > "$tmp/repeat"
printf changed > "$home/.local/bin/fdm-add"
if HOME="$home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null 2>&1; then
  echo 'installer overwrote a differing file' >&2
  exit 1
fi

# Symlink destinations must be refused rather than followed outside HOME.
symlink_home="$tmp/symlink-home"
outside_file="$tmp/outside-marker"
mkdir -p "$symlink_home"
printf outside > "$outside_file"
ln -s "$outside_file" "$symlink_home/fdm-native-host-wrapper.sh"
if HOME="$symlink_home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null 2>&1; then
  echo 'installer accepted a symlink destination' >&2
  exit 1
fi
test "$(cat "$outside_file")" = outside

HOME="$home" "$root/install.sh" --uninstall > "$tmp/uninstall"
test ! -e "$home/fdm-native-host-wrapper.sh"
test ! -e "$manifest"
test ! -e "$home/.local/share/applications/fdm-add.desktop"
test "$(cat "$home/.local/bin/fdm-add")" = changed

# Exercise Desktop Entry escaping for space, quote, dollar, backtick, percent,
# and backslash in the complete executable path.
special_home="$tmp/home with \"quotes\" and \$cash and \`ticks\` and 50% and \\slash"
mkdir -p "$special_home"
HOME="$special_home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null
python3 - "$special_home/.local/bin" "$special_home/.local/share/applications/fdm-add.desktop" <<'PY'
import sys
path = sys.argv[1] + "/fdm-add"
escaped = ''.join(('\\' + c) if c in '\\\"$' + chr(96) else c for c in path).replace('%', '%%')
with open(sys.argv[2], encoding='utf-8') as f:
    lines = f.read().splitlines()
exec_lines = [line for line in lines if line.startswith("Exec=")]
assert exec_lines == [f'Exec="{escaped}" %u'], exec_lines
PY

# Unsupported control characters in HOME must fail before writing files.
bad_home="$tmp/home
with newline"
if HOME="$bad_home" "$root/install.sh" --apply >/dev/null 2>&1; then
  echo 'installer accepted unsupported HOME characters' >&2
  exit 1
fi
test ! -e "$bad_home/.local/share/applications/fdm-add.desktop"

echo "All safe integration tests passed."