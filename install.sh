#!/bin/sh
# Per-user installer for the FDM Flatpak integration.
set -eu

mode=dry-run
if [ "$#" -gt 1 ]; then
  echo 'install.sh: use at most one option' >&2
  exit 2
fi
case "${1-}" in
  '') ;;
  --apply) mode=apply ;;
  --uninstall) mode=uninstall ;;
  --help)
    cat <<'EOF'
FDM Flatpak integration installer

Usage:
  sh ./install.sh             Preview the changes (does not write files)
  sh ./install.sh --apply     Install the integration
  sh ./install.sh --uninstall Remove unchanged integration files
  sh ./install.sh --help      Show this help

The preview is read-only. Review it before running the installer with --apply.

The installer:
- Installs files only in your home folder; it does not use sudo.
- Requires Flatpak and the FDM Flatpak to be installed before --apply.
- Never overwrites a different existing file or follows a symlink.
- Does not install Firefox, the FDM extension, or xdg-native-messaging-proxy.
- Removes only files that still match the versions supplied by this project.
EOF
    exit 0 ;;
  *) echo "install.sh: unknown option: $1" >&2; exit 2 ;;
esac

: "${HOME:?HOME must be set}"
case "$HOME" in /*) ;; *) echo 'install.sh: HOME must be an absolute path' >&2; exit 2 ;; esac

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
wrapper="$HOME/fdm-native-host-wrapper.sh"
manifest_dir="$HOME/.mozilla/native-messaging-hosts"
manifest="$manifest_dir/org.freedownloadmanager.fdm5.cnh.json"
helper_dir="$HOME/.local/bin"
helper="$helper_dir/fdm-add"
apps_dir="$HOME/.local/share/applications"
desktop="$apps_dir/fdm-add.desktop"

json_escape() {
  case "$1" in *[!\ -~]*) echo 'install.sh: HOME contains unsupported characters' >&2; return 1 ;; esac
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

desktop_escape() {
  case "$1" in
    *[!\ -~]*|*=*) echo 'install.sh: executable path contains unsupported characters' >&2; return 1 ;;
  esac
  case "$1" in *[!A-Za-z0-9_./-]*) quote='"' ;; *) quote= ;; esac
  printf '%s' "$quote"
  # Exec quoting is applied after the desktop-entry string escape layer:
  # backslashes need four copies; quote, dollar and backtick need two.
  # shellcheck disable=SC2016
  printf '%s' "$1" | sed 's/\\/\\\\\\\\/g; s/"/\\\\"/g; s/\$/\\\\$/g; s/`/\\\\`/g; s/%/%%/g'
  printf '%s' "$quote"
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
  escaped=$(desktop_escape "$helper")
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      'Exec=@FDM_ADD_EXECUTABLE@ %u') printf 'Exec=%s %%u\n' "$escaped" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$root/link-handler/fdm-add.desktop.in"
}

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/fdm-flatpak-install.XXXXXX")
cleanup() { rm -rf "$tmpdir"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
render_manifest > "$tmpdir/manifest"
render_desktop > "$tmpdir/desktop"

# Reject symlinks in every existing component, including a symlinked HOME.
check_path() {
  path=$1
  current=
  old_ifs=$IFS
  IFS=/
  set -f
  # Split absolute paths without evaluating their contents.
  # shellcheck disable=SC2086
  set -- $path
  set +f
  IFS=$old_ifs
  for component do
    [ -n "$component" ] || continue
    current="$current/$component"
    if [ -L "$current" ]; then
      printf 'install.sh: refusing symlink path component: %s\n' "$current" >&2
      return 1
    fi
  done
}

check_target() {
  target=$1 source=$2
  check_path "$(dirname -- "$target")"
  if [ -L "$target" ]; then
    printf 'install.sh: refusing symlink destination: %s\n' "$target" >&2
    return 1
  fi
  if [ -e "$target" ]; then
    if cmp -s "$source" "$target"; then
      if [ "$mode" = uninstall ]; then
        printf 'remove matching file: %s\n' "$target"
      else
        printf 'identical, skip: %s\n' "$target"
      fi
      return 0
    fi
    if [ "$mode" = uninstall ]; then
      printf 'leave differing file: %s\n' "$target"
      return 0
    fi
    printf 'install.sh: refusing to overwrite differing file: %s\n' "$target" >&2
    return 1
  fi
  if [ "$mode" = uninstall ]; then
    printf 'already absent: %s\n' "$target"
  else
    printf '%s: %s\n' "$mode" "$target"
  fi
}

# Inspect all destinations before making any change. This avoids partial work
# when an ordinary conflict or unsafe path is already present.
check_target "$wrapper" "$root/native-host/fdm-native-host-wrapper.sh"
check_target "$manifest" "$tmpdir/manifest"
check_target "$helper" "$root/link-handler/fdm-add"
check_target "$desktop" "$tmpdir/desktop"

if [ "$mode" = dry-run ]; then
  printf '\nPreview complete. No files were changed.\n'
  printf 'To install, run: sh ./install.sh --apply\n'
  exit 0
fi

if [ "$mode" = apply ]; then
  command -v flatpak >/dev/null 2>&1 || { echo 'install.sh: flatpak command not found' >&2; exit 1; }
  flatpak info org.freedownloadmanager.Manager >/dev/null 2>&1 || {
    echo 'install.sh: FDM Flatpak org.freedownloadmanager.Manager is not installed' >&2; exit 1;
  }
  flatpak run --command=sh org.freedownloadmanager.Manager -c \
    'test -x /app/extra/opt/freedownloadmanager/wenativehost' || {
    echo 'install.sh: FDM native host is missing or not executable inside the Flatpak' >&2; exit 1;
  }
fi

install_one() {
  target=$1 source=$2 executable=${3-no}
  if [ "$mode" = uninstall ]; then
    if [ -f "$target" ] && cmp -s "$source" "$target"; then rm -f "$target"; fi
    return
  fi
  if [ ! -e "$target" ]; then
    dir=$(dirname -- "$target")
    mkdir -p "$dir"
    # Recheck after creating directories, before writing into them.
    check_path "$dir"
    if [ -L "$target" ] || [ -e "$target" ]; then
      printf 'install.sh: destination changed during installation: %s\n' "$target" >&2
      return 1
    fi
    cp "$source" "$target"
  fi
  # ZIP extraction tools do not always preserve executable bits. Restore the
  # required bit on generated launchers, including identical files from an
  # earlier install whose mode was lost.
  if [ "$executable" = yes ] && [ -f "$target" ]; then
    chmod +x "$target"
  fi
}

install_one "$wrapper" "$root/native-host/fdm-native-host-wrapper.sh" yes
install_one "$manifest" "$tmpdir/manifest"
install_one "$helper" "$root/link-handler/fdm-add" yes
install_one "$desktop" "$tmpdir/desktop"

if [ "$mode" = uninstall ]; then
  printf '\nUninstall check complete. Any files you changed were left untouched.\n'
else
  printf '\nInstallation complete.\n'
  printf 'Next step: close Firefox completely, then open it again.\n'
fi
