#!/bin/sh
# Per-user installer for the FDM Flatpak integration.
set -eu

mode=dry-run
if [ "$#" -gt 1 ]; then
  echo 'install.sh: use at most one option' >&2
  exit 2
fi
case "${1-}" in
  "") ;;
  --apply) mode=apply ;;
  --uninstall) mode=uninstall ;;
  --help)
    cat <<'EOF'
Usage: install.sh [--apply|--uninstall|--help]

With no option, show the per-user installation plan without writing files.
--apply installs files under HOME; existing differing files are never replaced.
--uninstall removes only matching generated files under HOME.
EOF
    exit 0 ;;
  *) echo "install.sh: unknown option: $1" >&2; exit 2 ;;
esac

: "${HOME:?HOME must be set}"
case "$HOME" in /*) ;; *) echo "install.sh: HOME must be an absolute path" >&2; exit 2 ;; esac

root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
wrapper="$HOME/fdm-native-host-wrapper.sh"
manifest_dir="$HOME/.mozilla/native-messaging-hosts"
manifest="$manifest_dir/org.freedownloadmanager.fdm5.cnh.json"
helper_dir="$HOME/.local/bin"
helper="$helper_dir/fdm-add"
apps_dir="$HOME/.local/share/applications"
desktop="$apps_dir/fdm-add.desktop"

json_escape() {
  # HOME paths containing newlines/control characters are not supported.
  case "$1" in *[!\ -~]*|*'|'*) echo "install.sh: HOME contains unsupported characters" >&2; return 1 ;; esac
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

desktop_escape() {
  # Desktop Entry Exec arguments support printable ASCII paths. Reject control
  # and non-ASCII bytes rather than emitting an ambiguous desktop file.
  case "$1" in *[!\ -~]*) echo "install.sh: executable path contains unsupported characters" >&2; return 1 ;; esac
  # Escape the characters interpreted inside a quoted Exec argument. Percent
  # is doubled because Desktop Entry uses it to introduce field codes.
  printf '"'
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g; s/%/%%/g'
  printf '"'
}

render_manifest() {
  escaped=$(json_escape "$wrapper")
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      '  "path": "@NATIVE_HOST_WRAPPER@",') printf '  "path": "%s",\n' "$escaped" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$root/native-host/org.freedownloadmanager.fdm5.cnh.json.in"
}

render_desktop() {
  quoted=$(desktop_escape "$helper")
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      'Exec=@FDM_ADD_EXECUTABLE@ %u') printf 'Exec=%s %%u\n' "$quoted" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$root/link-handler/fdm-add.desktop.in"
}

check_target() {
  target=$1 source=$2
  if [ -e "$target" ]; then
    if cmp -s "$source" "$target"; then
      if [ "$mode" = uninstall ]; then
        printf 'remove matching file: %s\n' "$target"
        rm -f "$target"
      else
        printf 'identical, skip: %s\n' "$target"
      fi
      return 0
    fi
    if [ "$mode" = uninstall ]; then
      printf 'leave differing file: %s\n' "$target"
      return 0
    else
      printf 'refuse differing file: %s\n' "$target" >&2
      return 1
    fi
  fi
  if [ "$mode" = uninstall ]; then
    printf 'already absent: %s\n' "$target"
    return 0
  fi
  printf '%s: %s\n' "$mode" "$target"
  if [ "$mode" = apply ]; then
    mkdir -p "$(dirname -- "$target")"
    cp "$source" "$target"
  fi
}

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/fdm-flatpak-install.XXXXXX")
trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM
render_manifest > "$tmpdir/manifest"
render_desktop > "$tmpdir/desktop"

if [ "$mode" = apply ]; then
  command -v flatpak >/dev/null 2>&1 || { echo 'install.sh: flatpak command not found' >&2; exit 1; }
  flatpak info org.freedownloadmanager.Manager >/dev/null 2>&1 || {
    echo 'install.sh: FDM Flatpak org.freedownloadmanager.Manager is not installed' >&2; exit 1;
  }
  flatpak run --command=sh org.freedownloadmanager.Manager -c \
    'test -x /app/extra/opt/freedownloadmanager/wenativehost' || {
    echo 'install.sh: FDM native host is missing or not executable inside the Flatpak' >&2; exit 1;
  }
  preflight_target() {
    target=$1 source=$2
    if [ -L "$target" ]; then
      printf 'install.sh: refusing symlink destination: %s\n' "$target" >&2
      return 1
    fi
    if [ -e "$target" ] && ! cmp -s "$source" "$target"; then
      printf 'install.sh: refusing to overwrite differing file: %s
' "$target" >&2
      return 1
    fi
  }
  preflight_target "$wrapper" "$root/native-host/fdm-native-host-wrapper.sh"
  preflight_target "$manifest" "$tmpdir/manifest"
  preflight_target "$helper" "$root/link-handler/fdm-add"
  preflight_target "$desktop" "$tmpdir/desktop"
fi

check_target "$wrapper" "$root/native-host/fdm-native-host-wrapper.sh"
check_target "$manifest" "$tmpdir/manifest"
check_target "$helper" "$root/link-handler/fdm-add"
check_target "$desktop" "$tmpdir/desktop"