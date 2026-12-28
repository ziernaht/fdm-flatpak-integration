#!/bin/sh
# Per-user installer for the FDM Flatpak integration.
set -eu
# Byte-wise pattern matching and sed behaviour, independent of the user's locale.
LC_ALL=C
export LC_ALL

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
  sh ./install.sh --apply     Install or upgrade the integration
  sh ./install.sh --uninstall Remove unchanged integration files
  sh ./install.sh --help      Show this help

The preview is read-only. Review it before running the installer with --apply.

The installer:
- Installs files only in your home folder; it does not use sudo.
- Requires Flatpak and the FDM Flatpak to be installed before --apply.
- Upgrades files that match an earlier version shipped by this project.
- Never overwrites any other existing file or follows a symlink.
- Does not install Firefox, the FDM extension, or xdg-native-messaging-proxy.
- Removes only files that match a version supplied by this project.
EOF
    exit 0 ;;
  *) echo "install.sh: unknown option: $1" >&2; exit 2 ;;
esac

: "${HOME:?HOME must be set}"
case "$HOME" in /*) ;; *) echo 'install.sh: HOME must be an absolute path' >&2; exit 2 ;; esac
# Non-ASCII (UTF-8) paths are fine in JSON and desktop entries; control
# characters such as newlines are not.
case "$HOME" in
  *[[:cntrl:]]*) echo 'install.sh: HOME contains unsupported characters (control characters)' >&2; exit 2 ;;
esac
if command -v iconv >/dev/null 2>&1 && ! printf '%s' "$HOME" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; then
  echo 'install.sh: HOME contains unsupported characters (not valid UTF-8)' >&2
  exit 2
fi

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
home_dir=$HOME
while [ "$home_dir" != / ]; do
  case "$home_dir" in
    */) home_dir=${home_dir%/} ;;
    *) break ;;
  esac
done
[ "$home_dir" = / ] && home_dir=
wrapper="$home_dir/fdm-native-host-wrapper.sh"
manifest="$home_dir/.mozilla/native-messaging-hosts/org.freedownloadmanager.fdm5.cnh.json"
helper="$home_dir/.local/bin/fdm-add"
desktop="$home_dir/.local/share/applications/fdm-add.desktop"

# SHA-256 of fdm-add versions shipped by earlier revisions of this project.
# A destination matching one of these is treated as ours: --apply upgrades it
# and --uninstall removes it. Add the outgoing hash whenever fdm-add changes.
legacy_helper_hashes='
64e68d0cd15c094370c98b7c740add59ab40d217ac3fe2cec66f74e400090a5e
64919e972ec683f35101951656c213a3af4b9422fba1e0602d45cd0468b91a18
5ce003f546f63c783fe36d9b4ba0fc8c2d026462a985ad0225f4835118e1ce2b
33e35a86875196a901a9ce90fab31c8ae65d84f3ade6debb1d42f4a35681d13b
44d7e28bd908abf12b539fb8b2388f8e15f5b0d3277912eaaa6020f2d1ac7291
'

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

desktop_escape() {
  case "$1" in
    *=*) echo 'install.sh: executable path contains unsupported characters (=)' >&2; return 1 ;;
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
staged=
cleanup() {
  [ -n "$staged" ] && rm -f "$staged"
  rm -rf "$tmpdir"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
render_manifest > "$tmpdir/manifest"
render_desktop > "$tmpdir/desktop"

# Reject symlinks from HOME (inclusive) downwards. Symlinks above HOME, such
# as /home -> /var/home on Fedora Atomic desktops, belong to the system layout
# and are not followed into anything the installer creates.
check_path() {
  path=$1
  case "$path" in
    "$home_dir"|"$home_dir"/*) rel=${path#"$home_dir"} ;;
    *) printf 'install.sh: refusing path outside HOME: %s\n' "$path" >&2; return 1 ;;
  esac
  current=$home_dir
  if [ -n "$current" ] && [ -L "$current" ]; then
    printf 'install.sh: refusing symlink path component: %s\n' "$current" >&2
    return 1
  fi
  old_ifs=$IFS
  IFS=/
  set -f
  # Split the path below HOME without evaluating its contents.
  # shellcheck disable=SC2086
  set -- $rel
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

file_sha256() {
  command -v sha256sum >/dev/null 2>&1 || return 1
  sha256sum < "$1" | { read -r digest _ && printf '%s' "$digest"; }
}

# True when $1 is a regular file whose hash is in the list $2.
is_legacy() {
  [ -n "$2" ] && [ -f "$1" ] && [ ! -L "$1" ] || return 1
  digest=$(file_sha256 "$1") || return 1
  for known in $2; do
    [ "$known" = "$digest" ] && return 0
  done
  return 1
}

problems=0
problem() {
  printf 'install.sh: %s\n' "$1" >&2
  problems=$((problems + 1))
}

check_target() {
  target=$1 source=$2 executable=${3-no} legacy=${4-}
  if ! check_path "$(dirname -- "$target")"; then
    problems=$((problems + 1))
    return 0
  fi
  if [ -L "$target" ]; then
    problem "refusing symlink destination: $target"
    return 0
  fi
  if [ -e "$target" ]; then
    if [ -d "$target" ]; then
      if [ "$mode" = uninstall ]; then
        printf 'leave directory: %s\n' "$target"
      else
        problem "refusing to overwrite directory: $target"
      fi
      return 0
    fi
    if cmp -s "$source" "$target"; then
      if [ "$mode" = uninstall ]; then
        printf 'remove matching file: %s\n' "$target"
      elif [ "$executable" = yes ] && [ ! -x "$target" ]; then
        printf 'fix mode (add +x): %s\n' "$target"
      else
        printf 'identical, skip: %s\n' "$target"
      fi
    elif is_legacy "$target" "$legacy"; then
      if [ "$mode" = uninstall ]; then
        printf 'remove older project version: %s\n' "$target"
      else
        printf 'upgrade older project version: %s\n' "$target"
      fi
    elif [ "$mode" = uninstall ]; then
      printf 'leave differing file: %s\n' "$target"
    else
      problem "refusing to overwrite differing file: $target"
    fi
    return 0
  fi
  if [ "$mode" = uninstall ]; then
    printf 'already absent: %s\n' "$target"
  else
    printf '%s: %s\n' "$mode" "$target"
  fi
}

# Prerequisites come first, so --apply never lists planned writes and then
# fails on a missing dependency.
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

# Inspect all destinations before making any change, and report every problem
# at once rather than stopping at the first.
check_target "$wrapper" "$root/native-host/fdm-native-host-wrapper.sh" yes
check_target "$manifest" "$tmpdir/manifest" no
check_target "$helper" "$root/link-handler/fdm-add" yes "$legacy_helper_hashes"
check_target "$desktop" "$tmpdir/desktop" no

if [ "$problems" -gt 0 ]; then
  printf '\ninstall.sh: %s problem(s) found; no files were changed.\n' "$problems" >&2
  exit 1
fi

if [ "$mode" = dry-run ]; then
  printf '\nPreview complete. No files were changed.\n'
  printf 'To install, run: sh ./install.sh --apply\n'
  exit 0
fi

install_one() {
  target=$1 source=$2 executable=${3-no} legacy=${4-}
  dir=$(dirname -- "$target")
  if [ "$mode" = uninstall ]; then
    if [ -f "$target" ] && [ ! -L "$target" ]; then
      if cmp -s "$source" "$target" || is_legacy "$target" "$legacy"; then
        rm -f "$target"
      fi
    fi
    return 0
  fi
  if [ -e "$target" ] || [ -L "$target" ]; then
    if ! cmp -s "$source" "$target"; then
      # Only a known older project version can reach this point.
      if ! is_legacy "$target" "$legacy"; then
        printf 'install.sh: destination changed during installation: %s\n' "$target" >&2
        return 1
      fi
      check_path "$dir"
      staged=$(mktemp "$dir/.fdm-flatpak-install.XXXXXX")
      cp "$source" "$staged"
      # Restore executable bit before rename so launchers are never non-executable.
      [ "$executable" = yes ] && chmod +x "$staged"
      mv -f "$staged" "$target"
      staged=
      return 0
    fi
    # ZIP extraction tools do not always preserve executable bits. Restore the
    # required bit on generated launchers, including identical files from an
    # earlier install whose mode was lost.
    if [ "$executable" = yes ] && [ -f "$target" ]; then
      chmod +x "$target"
    fi
  else
    mkdir -p "$dir"
    # Recheck after creating directories, before writing into them.
    check_path "$dir"
    if [ -L "$target" ] || [ -e "$target" ]; then
      printf 'install.sh: destination changed during installation: %s\n' "$target" >&2
      return 1
    fi
    staged=$(mktemp "$dir/.fdm-flatpak-install.XXXXXX")
    cp "$source" "$staged"
    [ "$executable" = yes ] && chmod +x "$staged"
    mv -f "$staged" "$target"
    staged=
  fi
}

install_one "$wrapper" "$root/native-host/fdm-native-host-wrapper.sh" yes
install_one "$manifest" "$tmpdir/manifest"
install_one "$helper" "$root/link-handler/fdm-add" yes "$legacy_helper_hashes"
install_one "$desktop" "$tmpdir/desktop"

if [ "$mode" = uninstall ]; then
  printf '\nUninstall check complete. Any files you changed were left untouched.\n'
else
  printf '\nInstallation complete.\n'
  printf 'Next step: close Firefox completely, then open it again.\n'
fi
