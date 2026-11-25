#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/fdm-flatpak-test.XXXXXX")
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

for script in "$root/install.sh" "$root/native-host/fdm-native-host-wrapper.sh" "$root/link-handler/fdm-add" "$root/tests/test.sh"; do
  sh -n "$script"
done
cmp "$root/native-host/fdm-native-host-wrapper.sh" "$root/reference/original/fdm-native-host-wrapper.sh"
# The active helper intentionally adds a bounded five-second rejection notice
# while keeping the original link validation and launch behaviour.
sed 's/notify-send -a /notify-send -t 5000 -a /' "$root/reference/original/fdm-add" |
  cmp - "$root/link-handler/fdm-add"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/flatpak" <<'EOF'
#!/bin/sh
case "$1" in info|run) exit 0 ;; *) exit 99 ;; esac
EOF
chmod +x "$tmp/bin/flatpak"

home="$tmp/home"
mkdir -p "$home"
HOME="$home" "$root/install.sh" > "$tmp/initial-plan"
test ! -e "$home/fdm-native-host-wrapper.sh"
HOME="$home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply > "$tmp/apply"

manifest="$home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
desktop="$home/.local/share/applications/fdm-add.desktop"
python3 - "$manifest" "$home/fdm-native-host-wrapper.sh" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
assert data == {
    "name": "org.freedownloadmanager.fdm5.cnh",
    "description": "Free Download Manager native messaging host",
    "path": sys.argv[2],
    "type": "stdio",
    "allowed_extensions": ["fdm_ffext2@freedownloadmanager.org"],
}
PY
cmp "$home/fdm-native-host-wrapper.sh" "$root/reference/original/fdm-native-host-wrapper.sh"
cmp "$home/.local/bin/fdm-add" "$root/reference/original/fdm-add"
python3 - "$root" "$home" "$manifest" "$desktop" <<'PY'
import pathlib, sys
root, home, manifest, desktop = map(pathlib.Path, sys.argv[1:])
for actual, snapshot in [
    (manifest, root / "reference/original/org.freedownloadmanager.fdm5.cnh.json"),
    (desktop, root / "reference/original/fdm-add.desktop"),
]:
    expected = snapshot.read_bytes().replace(b"/var/home/example-user", str(home).encode())
    assert actual.read_bytes() == expected, f"rendered file differs from {snapshot.name}"
PY
test -x "$home/fdm-native-host-wrapper.sh"
test -x "$home/.local/bin/fdm-add"
if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$desktop"
else
  echo 'SKIP: desktop-file-validate is not installed'
fi

# Default dry-run against a fully populated simulated HOME must skip all files.
before=$(find "$home" -type f -exec sha256sum {} \; | sort)
HOME="$home" "$root/install.sh" > "$tmp/populated-dry-run"
test "$(grep -c '^identical, skip:' "$tmp/populated-dry-run")" -eq 4
after=$(find "$home" -type f -exec sha256sum {} \; | sort)
test "$before" = "$after"

# Repeated apply skips identical destinations; a changed file blocks the full install.
HOME="$home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply > "$tmp/repeat"
test "$(grep -c '^identical, skip:' "$tmp/repeat")" -eq 4
printf changed > "$home/.local/bin/fdm-add"
if HOME="$home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply > "$tmp/collision.out" 2> "$tmp/collision.err"; then
  echo 'installer overwrote a differing file' >&2
  exit 1
fi
grep 'refusing to overwrite differing file' "$tmp/collision.err" >/dev/null
test -f "$home/fdm-native-host-wrapper.sh"

# A conflict in the last destination is found before any earlier file is made.
collision_home="$tmp/preflight-home"
mkdir -p "$collision_home/.local/share/applications"
printf user-owned > "$collision_home/.local/share/applications/fdm-add.desktop"
if HOME="$collision_home" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null 2>&1; then
  echo 'installer did not preflight all destinations' >&2
  exit 1
fi
test ! -e "$collision_home/fdm-native-host-wrapper.sh"
test ! -e "$collision_home/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
test ! -e "$collision_home/.local/bin/fdm-add"

# Symlink destination and symlinked parent directories are rejected without
# following the link or changing an external marker.
outside="$tmp/outside-marker"
printf marker > "$outside"
for which in target parent; do
  linkhome="$tmp/symlink-$which"
  mkdir -p "$linkhome"
  if [ "$which" = target ]; then
    ln -s "$outside" "$linkhome/fdm-native-host-wrapper.sh"
  else
    ln -s "$tmp" "$linkhome/.mozilla"
  fi
  if HOME="$linkhome" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply > /dev/null 2>&1; then
    echo "installer accepted symlink $which" >&2
    exit 1
  fi
  test "$(cat "$outside")" = marker
  if [ "$which" = target ]; then
    test -L "$linkhome/fdm-native-host-wrapper.sh"
  else
    test ! -e "$linkhome/fdm-native-host-wrapper.sh"
  fi
done

# Invalid inputs are rejected before any launcher can execute. No accepted URL
# is ever passed to this helper during tests.
mkdir -p "$tmp/launcher-bin"
cat > "$tmp/launcher-bin/flatpak" <<EOF
#!/bin/sh
printf called >> '$tmp/launcher.log'
exit 0
EOF
chmod +x "$tmp/launcher-bin/flatpak"
cat > "$tmp/launcher-bin/notify-send" <<EOF
#!/bin/sh
printf '%s\\n' "\$@" >> '$tmp/notify.log'
EOF
chmod +x "$tmp/launcher-bin/notify-send"
sed "s|/usr/bin/flatpak|$tmp/launcher-bin/flatpak|" "$root/link-handler/fdm-add" > "$tmp/fdm-add-test"
chmod +x "$tmp/fdm-add-test"
tab=$(printf '\t')
for invalid in 'file:///tmp/not-a-download' 'https://example.invalid/a b' "https://example.invalid/a${tab}tab"; do
  if PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" "$invalid" >/dev/null 2>&1; then
    echo "invalid URL unexpectedly accepted: $invalid" >&2
    exit 1
  fi
  test ! -e "$tmp/launcher.log"
done
# Each rejected link requests a five-second desktop notification timeout.
test "$(grep -c '^-t and escaping, including the regular unquoted path.
python3 - "$root" "$tmp" "$tmp/bin" <<'PY'
import json, os, shutil, subprocess, sys
root, tmp, fakebin = sys.argv[1:]
cases = [
    ("standard", os.path.join(tmp, "standard-home"), None),
    ("space", os.path.join(tmp, "home with spaces"), None),
    ("special", os.path.join(tmp, 'quotes " dollar $ backtick ` slash ' + chr(92) + ' percent %'), None),
]
for name, home, expected in cases:
    os.makedirs(home, exist_ok=True)
    subprocess.run([os.path.join(root, "install.sh"), "--apply"], env={**os.environ, "HOME": home, "PATH": fakebin + ":" + os.environ["PATH"]}, check=True, stdout=subprocess.DEVNULL)
    desktop = os.path.join(home, ".local/share/applications/fdm-add.desktop")
    line = next(line for line in open(desktop, encoding="utf-8") if line.startswith("Exec=" )).rstrip("\n")
    if name == "standard":
        assert line == f'Exec={home}/.local/bin/fdm-add %u', line
    else:
        path = os.path.join(home, ".local/bin/fdm-add")
        escaped = ''.join(
            chr(92) * 4 if c == chr(92) else
            chr(92) * 2 + c if c in '"$' + chr(96) else
            '%%' if c == '%' else c
            for c in path
        )
        assert line == f'Exec="{escaped}" %u', (line, escaped)
    manifest = os.path.join(home, ".mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json")
    with open(manifest, encoding="utf-8") as stream:
        data = json.load(stream)
    assert data["path"] == os.path.join(home, "fdm-native-host-wrapper.sh")
    validator = shutil.which("desktop-file-validate")
    if validator:
        subprocess.run([validator, desktop], check=True)
PY

# Uninstall removes generated files, but retains edited user files.
unhome="$tmp/uninstall-home"
mkdir -p "$unhome"
HOME="$unhome" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null
printf user-edit > "$unhome/.local/bin/fdm-add"
HOME="$unhome" "$root/install.sh" --uninstall > "$tmp/uninstall"
test ! -e "$unhome/fdm-native-host-wrapper.sh"
test ! -e "$unhome/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
test ! -e "$unhome/.local/share/applications/fdm-add.desktop"
test "$(cat "$unhome/.local/bin/fdm-add")" = user-edit

bad_home="$tmp/home
with newline"
if HOME="$bad_home" "$root/install.sh" > /dev/null 2>&1; then
  echo 'installer accepted unsupported HOME characters' >&2
  exit 1
fi
test ! -e "$bad_home/.local/share/applications/fdm-add.desktop"

echo 'All safe integration tests passed.'
 "$tmp/notify.log")" -eq 3
test "$(grep -c '^5000 and escaping, including the regular unquoted path.
python3 - "$root" "$tmp" "$tmp/bin" <<'PY'
import json, os, shutil, subprocess, sys
root, tmp, fakebin = sys.argv[1:]
cases = [
    ("standard", os.path.join(tmp, "standard-home"), None),
    ("space", os.path.join(tmp, "home with spaces"), None),
    ("special", os.path.join(tmp, 'quotes " dollar $ backtick ` slash ' + chr(92) + ' percent %'), None),
]
for name, home, expected in cases:
    os.makedirs(home, exist_ok=True)
    subprocess.run([os.path.join(root, "install.sh"), "--apply"], env={**os.environ, "HOME": home, "PATH": fakebin + ":" + os.environ["PATH"]}, check=True, stdout=subprocess.DEVNULL)
    desktop = os.path.join(home, ".local/share/applications/fdm-add.desktop")
    line = next(line for line in open(desktop, encoding="utf-8") if line.startswith("Exec=" )).rstrip("\n")
    if name == "standard":
        assert line == f'Exec={home}/.local/bin/fdm-add %u', line
    else:
        path = os.path.join(home, ".local/bin/fdm-add")
        escaped = ''.join(
            chr(92) * 4 if c == chr(92) else
            chr(92) * 2 + c if c in '"$' + chr(96) else
            '%%' if c == '%' else c
            for c in path
        )
        assert line == f'Exec="{escaped}" %u', (line, escaped)
    manifest = os.path.join(home, ".mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json")
    with open(manifest, encoding="utf-8") as stream:
        data = json.load(stream)
    assert data["path"] == os.path.join(home, "fdm-native-host-wrapper.sh")
    validator = shutil.which("desktop-file-validate")
    if validator:
        subprocess.run([validator, desktop], check=True)
PY

# Uninstall removes generated files, but retains edited user files.
unhome="$tmp/uninstall-home"
mkdir -p "$unhome"
HOME="$unhome" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null
printf user-edit > "$unhome/.local/bin/fdm-add"
HOME="$unhome" "$root/install.sh" --uninstall > "$tmp/uninstall"
test ! -e "$unhome/fdm-native-host-wrapper.sh"
test ! -e "$unhome/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
test ! -e "$unhome/.local/share/applications/fdm-add.desktop"
test "$(cat "$unhome/.local/bin/fdm-add")" = user-edit

bad_home="$tmp/home
with newline"
if HOME="$bad_home" "$root/install.sh" > /dev/null 2>&1; then
  echo 'installer accepted unsupported HOME characters' >&2
  exit 1
fi
test ! -e "$bad_home/.local/share/applications/fdm-add.desktop"

echo 'All safe integration tests passed.'
 "$tmp/notify.log")" -eq 3

# Desktop Exec path quoting and escaping, including the regular unquoted path.
python3 - "$root" "$tmp" "$tmp/bin" <<'PY'
import json, os, shutil, subprocess, sys
root, tmp, fakebin = sys.argv[1:]
cases = [
    ("standard", os.path.join(tmp, "standard-home"), None),
    ("space", os.path.join(tmp, "home with spaces"), None),
    ("special", os.path.join(tmp, 'quotes " dollar $ backtick ` slash ' + chr(92) + ' percent %'), None),
]
for name, home, expected in cases:
    os.makedirs(home, exist_ok=True)
    subprocess.run([os.path.join(root, "install.sh"), "--apply"], env={**os.environ, "HOME": home, "PATH": fakebin + ":" + os.environ["PATH"]}, check=True, stdout=subprocess.DEVNULL)
    desktop = os.path.join(home, ".local/share/applications/fdm-add.desktop")
    line = next(line for line in open(desktop, encoding="utf-8") if line.startswith("Exec=" )).rstrip("\n")
    if name == "standard":
        assert line == f'Exec={home}/.local/bin/fdm-add %u', line
    else:
        path = os.path.join(home, ".local/bin/fdm-add")
        escaped = ''.join(
            chr(92) * 4 if c == chr(92) else
            chr(92) * 2 + c if c in '"$' + chr(96) else
            '%%' if c == '%' else c
            for c in path
        )
        assert line == f'Exec="{escaped}" %u', (line, escaped)
    manifest = os.path.join(home, ".mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json")
    with open(manifest, encoding="utf-8") as stream:
        data = json.load(stream)
    assert data["path"] == os.path.join(home, "fdm-native-host-wrapper.sh")
    validator = shutil.which("desktop-file-validate")
    if validator:
        subprocess.run([validator, desktop], check=True)
PY

# Uninstall removes generated files, but retains edited user files.
unhome="$tmp/uninstall-home"
mkdir -p "$unhome"
HOME="$unhome" PATH="$tmp/bin:$PATH" "$root/install.sh" --apply >/dev/null
printf user-edit > "$unhome/.local/bin/fdm-add"
HOME="$unhome" "$root/install.sh" --uninstall > "$tmp/uninstall"
test ! -e "$unhome/fdm-native-host-wrapper.sh"
test ! -e "$unhome/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
test ! -e "$unhome/.local/share/applications/fdm-add.desktop"
test "$(cat "$unhome/.local/bin/fdm-add")" = user-edit

bad_home="$tmp/home
with newline"
if HOME="$bad_home" "$root/install.sh" > /dev/null 2>&1; then
  echo 'installer accepted unsupported HOME characters' >&2
  exit 1
fi
test ! -e "$bad_home/.local/share/applications/fdm-add.desktop"

echo 'All safe integration tests passed.'
