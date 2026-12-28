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
# Every earlier fdm-add must stay recognisable so that --apply can upgrade it.
# The original snapshot is the oldest; its hash must be in the legacy list,
# and the current helper must not be.
original_helper_hash=$(sha256sum < "$root/reference/original/fdm-add" | cut -d' ' -f1)
grep -Fx "$original_helper_hash" "$root/install.sh" >/dev/null
current_helper_hash=$(sha256sum < "$root/link-handler/fdm-add" | cut -d' ' -f1)
if grep -Fx "$current_helper_hash" "$root/install.sh" >/dev/null; then
  echo 'the current fdm-add hash must not be listed as a legacy version' >&2
  exit 1
fi

mkdir -p "$tmp/bin"
cat > "$tmp/bin/flatpak" <<'EOF'
#!/bin/sh
case "$1" in info|run) exit 0 ;; *) exit 99 ;; esac
EOF
chmod +x "$tmp/bin/flatpak"

home="$tmp/home"
mkdir -p "$home"
HOME="$home" sh "$root/install.sh" > "$tmp/initial-plan"
test ! -e "$home/fdm-native-host-wrapper.sh"
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply > "$tmp/apply"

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
cmp "$root/link-handler/fdm-add" "$home/.local/bin/fdm-add"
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

# Simulate a ZIP extractor that dropped source executable bits. The installer
# must still create working launchers from those non-executable source files.
stripped_root="$tmp/stripped-project"
mkdir -p "$stripped_root/native-host" "$stripped_root/link-handler"
cp "$root/install.sh" "$stripped_root/install.sh"
cp "$root/native-host/fdm-native-host-wrapper.sh" "$stripped_root/native-host/fdm-native-host-wrapper.sh"
cp "$root/native-host/org.freedownloadmanager.fdm5.cnh.json.in" "$stripped_root/native-host/org.freedownloadmanager.fdm5.cnh.json.in"
cp "$root/link-handler/fdm-add" "$stripped_root/link-handler/fdm-add"
cp "$root/link-handler/fdm-add.desktop.in" "$stripped_root/link-handler/fdm-add.desktop.in"
chmod a-x "$stripped_root/native-host/fdm-native-host-wrapper.sh" "$stripped_root/link-handler/fdm-add"
stripped_home="$tmp/stripped-home"
mkdir -p "$stripped_home"
HOME="$stripped_home" PATH="$tmp/bin:$PATH" sh "$stripped_root/install.sh" --apply >/dev/null
test -x "$stripped_home/fdm-native-host-wrapper.sh"
test -x "$stripped_home/.local/bin/fdm-add"

# Re-applying also repairs the mode if an identical installed launcher lost
# its executable bit after the first installation, and preview reports it.
chmod a-x "$stripped_home/fdm-native-host-wrapper.sh" "$stripped_home/.local/bin/fdm-add"
HOME="$stripped_home" sh "$stripped_root/install.sh" > "$tmp/mode-preview"
test "$(grep -c '^fix mode (add +x):' "$tmp/mode-preview")" -eq 2
HOME="$stripped_home" PATH="$tmp/bin:$PATH" sh "$stripped_root/install.sh" --apply >/dev/null
test -x "$stripped_home/fdm-native-host-wrapper.sh"
test -x "$stripped_home/.local/bin/fdm-add"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$desktop"
else
  echo 'SKIP: desktop-file-validate is not installed'
fi

# Default dry-run against a fully populated simulated HOME must skip all files.
before=$(find "$home" -type f -exec sha256sum {} \; | sort)
HOME="$home" sh "$root/install.sh" > "$tmp/populated-dry-run"
test "$(grep -c '^identical, skip:' "$tmp/populated-dry-run")" -eq 4
after=$(find "$home" -type f -exec sha256sum {} \; | sort)
test "$before" = "$after"

# Repeated apply skips identical destinations; a changed file blocks the full install.
HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply > "$tmp/repeat"
test "$(grep -c '^identical, skip:' "$tmp/repeat")" -eq 4
printf changed > "$home/.local/bin/fdm-add"
if HOME="$home" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply > "$tmp/collision.out" 2> "$tmp/collision.err"; then
  echo 'installer overwrote a differing file' >&2
  exit 1
fi
grep 'refusing to overwrite differing file' "$tmp/collision.err" >/dev/null
test -f "$home/fdm-native-host-wrapper.sh"

# A conflict in the last destination is found before any earlier file is made.
collision_home="$tmp/preflight-home"
mkdir -p "$collision_home/.local/share/applications"
printf user-owned > "$collision_home/.local/share/applications/fdm-add.desktop"
if HOME="$collision_home" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply >/dev/null 2>&1; then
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
  if HOME="$linkhome" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply > /dev/null 2>&1; then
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

# Invalid inputs are rejected before any launcher can execute. Accepted URLs
# only ever reach a fake flatpak that records its arguments.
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
rejected=0
for invalid in 'file:///tmp/not-a-download' 'https://example.invalid/a b' "https://example.invalid/a${tab}tab" \
    '' 'http://' 'https:///no-host' 'ftp://' 'magnet:' 'magnet:xt=urn:btih:abc' \
    'fdm-add://https://example.invalid/x' 'javascript:alert(1)' \
    'http://:80' 'http://@example.invalid' 'http://?q=1' 'http://#frag' \
    'http://.' 'http://..' 'http://.:80' 'http://[]/x' 'http://[:80' 'http://user@'; do
  if PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" "$invalid" >/dev/null 2>&1; then
    echo "invalid URL unexpectedly accepted: $invalid" >&2
    exit 1
  fi
  test ! -e "$tmp/launcher.log"
  rejected=$((rejected + 1))
done
# Missing or extra arguments are also rejected.
if PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" >/dev/null 2>&1; then
  echo 'fdm-add accepted zero arguments' >&2
  exit 1
fi
rejected=$((rejected + 1))
if PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" 'https://example.invalid/1' 'https://example.invalid/2' >/dev/null 2>&1; then
  echo 'fdm-add accepted two arguments' >&2
  exit 1
fi
rejected=$((rejected + 1))
test ! -e "$tmp/launcher.log"
# Each rejected link requests a five-second desktop notification timeout.
test "$(grep -c '^-t$' "$tmp/notify.log")" -eq "$rejected"
test "$(grep -c '^5000$' "$tmp/notify.log")" -eq "$rejected"

# Accepted links reach flatpak as exactly one final URL argument. Both the
# fdm-add: prefix and schemes are case-insensitive. Wayland is forced only
# inside a Wayland session when QT_QPA_PLATFORM is unset, and the architecture
# is left to Flatpak.
cat > "$tmp/launcher-bin/flatpak" <<EOF
#!/bin/sh
printf '%s\\n' "\$@" > '$tmp/launch-args'
EOF
for valid in 'https://example.invalid/file.iso' 'HTTPS://example.invalid/file.iso' \
    'fdm-add:http://example.invalid/a?b=c' 'FDM-ADD:https://example.invalid/a' \
    'Fdm-Add:ftp://example.invalid/pub/x' 'ftp://example.invalid/pub/x' \
    'magnet:?xt=urn:btih:abc' 'Magnet:?xt=urn:btih:abc' 'https://example.invalid/caf%C3%A9' \
    'http://[::1]:8080/x' 'http://user:pass@example.invalid/x'; do
  rm -f "$tmp/launch-args"
  case "$valid" in
    [Ff][Dd][Mm]-[Aa][Dd][Dd]:*) expected_url=${valid#????????} ;;
    *) expected_url=$valid ;;
  esac
  env -u QT_QPA_PLATFORM PATH="$tmp/launcher-bin:$PATH" WAYLAND_DISPLAY=wayland-0 "$tmp/fdm-add-test" "$valid"
  test "$(tail -n 1 "$tmp/launch-args")" = "$expected_url"
  test "$(sed -n '$=' "$tmp/launch-args")" -eq 6
  grep -Fx -- '--env=QT_QPA_PLATFORM=wayland' "$tmp/launch-args" >/dev/null
  if grep -- '--arch' "$tmp/launch-args" >/dev/null; then
    echo 'fdm-add pinned an architecture' >&2
    exit 1
  fi
done
rm -f "$tmp/launch-args"
env -u WAYLAND_DISPLAY -u QT_QPA_PLATFORM PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" 'https://example.invalid/x'
test "$(tail -n 1 "$tmp/launch-args")" = 'https://example.invalid/x'
if grep -F 'QT_QPA_PLATFORM' "$tmp/launch-args" >/dev/null; then
  echo 'fdm-add forced Wayland outside a Wayland session' >&2
  exit 1
fi
rm -f "$tmp/launch-args"
env WAYLAND_DISPLAY=wayland-0 QT_QPA_PLATFORM=xcb PATH="$tmp/launcher-bin:$PATH" "$tmp/fdm-add-test" 'https://example.invalid/x'
if grep -F 'QT_QPA_PLATFORM=wayland' "$tmp/launch-args" >/dev/null; then
  echo 'fdm-add overrode explicit QT_QPA_PLATFORM' >&2
  exit 1
fi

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
    subprocess.run(["sh", os.path.join(root, "install.sh"), "--apply"], env={**os.environ, "HOME": home, "PATH": fakebin + ":" + os.environ["PATH"]}, check=True, stdout=subprocess.DEVNULL)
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
HOME="$unhome" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply >/dev/null
printf user-edit > "$unhome/.local/bin/fdm-add"
HOME="$unhome" sh "$root/install.sh" --uninstall > "$tmp/uninstall"
test ! -e "$unhome/fdm-native-host-wrapper.sh"
test ! -e "$unhome/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
test ! -e "$unhome/.local/share/applications/fdm-add.desktop"
test "$(cat "$unhome/.local/bin/fdm-add")" = user-edit

# Upgrade path: an fdm-add from an earlier project version is previewed as an
# upgrade, replaced by --apply, and removed by --uninstall.
uphome="$tmp/upgrade-home"
mkdir -p "$uphome"
HOME="$uphome" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply >/dev/null
cp "$root/reference/original/fdm-add" "$uphome/.local/bin/fdm-add"
chmod 644 "$uphome/.local/bin/fdm-add"
HOME="$uphome" sh "$root/install.sh" > "$tmp/upgrade-preview"
grep -F "upgrade older project version: $uphome/.local/bin/fdm-add" "$tmp/upgrade-preview" >/dev/null
cmp "$root/reference/original/fdm-add" "$uphome/.local/bin/fdm-add"
HOME="$uphome" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply > "$tmp/upgrade-apply"
cmp "$root/link-handler/fdm-add" "$uphome/.local/bin/fdm-add"
test -x "$uphome/.local/bin/fdm-add"
test -z "$(find "$uphome/.local/bin" -name '.fdm-flatpak-install.*')"
cp "$root/reference/original/fdm-add" "$uphome/.local/bin/fdm-add"
HOME="$uphome" sh "$root/install.sh" --uninstall > "$tmp/upgrade-uninstall"
grep -F 'remove older project version' "$tmp/upgrade-uninstall" >/dev/null
test ! -e "$uphome/.local/bin/fdm-add"
test ! -e "$uphome/fdm-native-host-wrapper.sh"

# Every conflict is reported in one run, in preview and apply, and nothing is
# written.
multi_home="$tmp/multi-conflict-home"
mkdir -p "$multi_home/.local/bin" "$multi_home/.local/share/applications"
printf user-owned > "$multi_home/.local/bin/fdm-add"
printf user-owned > "$multi_home/.local/share/applications/fdm-add.desktop"
for run_mode in --preview --apply; do
  if [ "$run_mode" = --preview ]; then set --; else set -- "$run_mode"; fi
  if HOME="$multi_home" PATH="$tmp/bin:$PATH" sh "$root/install.sh" "$@" > "$tmp/multi.out" 2> "$tmp/multi.err"; then
    echo 'installer accepted conflicting files' >&2
    exit 1
  fi
  test "$(grep -c 'refusing to overwrite differing file' "$tmp/multi.err")" -eq 2
  grep -F '2 problem(s) found; no files were changed.' "$tmp/multi.err" >/dev/null
  test ! -e "$multi_home/fdm-native-host-wrapper.sh"
done

# --apply checks prerequisites before printing any planned change.
mkdir -p "$tmp/no-fdm-bin"
printf '#!/bin/sh\nexit 1\n' > "$tmp/no-fdm-bin/flatpak"
chmod +x "$tmp/no-fdm-bin/flatpak"
prereq_home="$tmp/prereq-home"
mkdir -p "$prereq_home"
if HOME="$prereq_home" PATH="$tmp/no-fdm-bin:$PATH" sh "$root/install.sh" --apply > "$tmp/prereq.out" 2> "$tmp/prereq.err"; then
  echo 'installer ignored a missing FDM Flatpak' >&2
  exit 1
fi
test ! -s "$tmp/prereq.out"
grep -F 'FDM Flatpak org.freedownloadmanager.Manager is not installed' "$tmp/prereq.err" >/dev/null
test ! -e "$prereq_home/fdm-native-host-wrapper.sh"

# A symlink above HOME (Fedora Atomic: /home -> /var/home) is accepted, but a
# symlinked HOME itself is still rejected.
mkdir -p "$tmp/var-home/user"
ln -s "$tmp/var-home" "$tmp/home-link"
HOME="$tmp/home-link/user" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply >/dev/null
test -f "$tmp/var-home/user/.local/bin/fdm-add"
grep -F "\"path\": \"$tmp/home-link/user/fdm-native-host-wrapper.sh\"" \
  "$tmp/var-home/user/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json" >/dev/null
mkdir -p "$tmp/real-home"
ln -s "$tmp/real-home" "$tmp/linked-home"
if HOME="$tmp/linked-home" PATH="$tmp/bin:$PATH" sh "$root/install.sh" >/dev/null 2>&1; then
  echo 'installer accepted a symlinked HOME' >&2
  exit 1
fi

# Non-ASCII (UTF-8) home folders work.
python3 - "$root" "$tmp" "$tmp/bin" <<'PY'
import json, os, shutil, subprocess, sys
root, tmp, fakebin = sys.argv[1:]
home = os.path.join(tmp, "Jörg Müller 日本")
os.makedirs(home)
subprocess.run(["sh", os.path.join(root, "install.sh"), "--apply"], check=True, stdout=subprocess.DEVNULL,
               env={**os.environ, "HOME": home, "PATH": fakebin + ":" + os.environ["PATH"]})
manifest = os.path.join(home, ".mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json")
with open(manifest, encoding="utf-8") as f:
    assert json.load(f)["path"] == os.path.join(home, "fdm-native-host-wrapper.sh")
desktop = os.path.join(home, ".local/share/applications/fdm-add.desktop")
exec_line = next(l for l in open(desktop, encoding="utf-8") if l.startswith("Exec="))
assert exec_line == f'Exec="{home}/.local/bin/fdm-add" %u\n', exec_line
if shutil.which("desktop-file-validate"):
    subprocess.run(["desktop-file-validate", desktop], check=True)
PY

bad_home="$tmp/home
with newline"
if HOME="$bad_home" sh "$root/install.sh" > /dev/null 2>&1; then
  echo 'installer accepted unsupported HOME characters' >&2
  exit 1
fi
test ! -e "$bad_home/.local/share/applications/fdm-add.desktop"

# Multiple trailing slashes in HOME are normalized cleanly.
double_home="$tmp/double-home"
mkdir -p "$double_home"
HOME="$double_home//" PATH="$tmp/bin:$PATH" sh "$root/install.sh" --apply >/dev/null
test -f "$double_home/fdm-native-host-wrapper.sh"

# Directory destination produces a clear directory error and is left intact.
dir_home="$tmp/dir-home"
mkdir -p "$dir_home/.local/bin/fdm-add"
if HOME="$dir_home" sh "$root/install.sh" >"$tmp/dir.out" 2>"$tmp/dir.err"; then
  echo 'installer accepted a directory destination' >&2
  exit 1
fi
grep -F 'refusing to overwrite directory' "$tmp/dir.err" >/dev/null
HOME="$dir_home" sh "$root/install.sh" --uninstall >"$tmp/dir-un.out"
grep -F 'leave directory:' "$tmp/dir-un.out" >/dev/null
test -d "$dir_home/.local/bin/fdm-add"

# A failed staged copy cleans up the temporary file in the destination folder.
stage_home="$tmp/stage-home"
mkdir -p "$stage_home/.local/bin" "$tmp/fail-cp-bin"
cp "$root/reference/original/fdm-add" "$stage_home/.local/bin/fdm-add"
real_cp=$(command -v cp)
cat > "$tmp/fail-cp-bin/cp" <<EOF
#!/bin/sh
case "\$2" in
  *.fdm-flatpak-install.*) echo partial > "\$2"; exit 1 ;;
  *) exec "$real_cp" "\$@" ;;
esac
EOF
chmod +x "$tmp/fail-cp-bin/cp"
if HOME="$stage_home" PATH="$tmp/fail-cp-bin:$tmp/bin:$PATH" sh "$root/install.sh" --apply >/dev/null 2>&1; then
  echo 'installer ignored a failed staged copy' >&2
  exit 1
fi
test -z "$(find "$stage_home/.local/bin" -name '.fdm-flatpak-install.*')"

echo 'All safe integration tests passed.'
