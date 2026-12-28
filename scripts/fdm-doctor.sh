#!/bin/sh
# Read-only diagnostics for the FDM Flatpak integration.
# Changes nothing: it only reads files and runs read-only flatpak/package-manager queries.
set -eu

FDM_APP=org.freedownloadmanager.Manager
FF_APP=org.mozilla.firefox
HOST_NAME=org.freedownloadmanager.fdm5.cnh
EXT_ID=fdm_ffext2@freedownloadmanager.org
NATIVE_HOST=/app/extra/opt/freedownloadmanager/wenativehost
PROXY_PKG=xdg-native-messaging-proxy
PROXY_BUS=org.freedesktop.NativeMessagingProxy
PREF=widget.use-xdg-desktop-portal.native-messaging-proxy
MIN_FIREFOX=157

case "${1-}" in
  '') ;;
  --help|-h)
    cat <<'EOF'
FDM Flatpak integration doctor

Usage:
  sh ./scripts/fdm-doctor.sh

Checks, without changing anything, that the prerequisites and installed files
for the FDM Flatpak integration are in place. Exits 1 if any check fails;
warnings do not affect the exit status.
EOF
    exit 0 ;;
  *) echo "fdm-doctor: unknown option: $1" >&2; exit 2 ;;
esac

: "${HOME:?HOME must be set}"
home_dir=$HOME
while [ "$home_dir" != / ]; do
  case "$home_dir" in
    */) home_dir=${home_dir%/} ;;
    *) break ;;
  esac
done
[ "$home_dir" = / ] && home_dir=

fails=0
warns=0
ok()   { printf '[ OK ]   %s\n' "$1"; }
warn() { printf '[WARN]   %s\n' "$1"; warns=$((warns + 1)); }
fail() { printf '[FAIL]   %s\n' "$1"; fails=$((fails + 1)); }

have_flatpak=0
if command -v flatpak >/dev/null 2>&1; then
  have_flatpak=1
  ok 'flatpak command found'
else
  fail 'flatpak command not found'
fi

if [ "$have_flatpak" -eq 1 ]; then
  if flatpak info "$FDM_APP" >/dev/null 2>&1; then
    ok "FDM Flatpak installed ($FDM_APP)"
    if flatpak run --command=sh "$FDM_APP" -c "test -x $NATIVE_HOST" >/dev/null 2>&1; then
      ok "FDM native host present and executable ($NATIVE_HOST)"
    else
      fail "FDM native host missing or not executable at $NATIVE_HOST (an FDM update may have moved it)"
    fi
  else
    fail "FDM Flatpak not installed ($FDM_APP)"
  fi

  # One query serves both the presence and version checks. LC_ALL=C keeps the
  # "Version:" label untranslated.
  if ff_info=$(LC_ALL=C flatpak info "$FF_APP" 2>/dev/null); then
    ok "Firefox Flatpak installed ($FF_APP)"
    ff_version=$(printf '%s\n' "$ff_info" | sed -n 's/^[[:space:]]*Version:[[:space:]]*//p' | head -n 1)
    ff_major=${ff_version%%.*}
    case "$ff_major" in
      ''|*[!0-9]*) warn "could not read the Firefox version (need $MIN_FIREFOX or newer)" ;;
      *)
        if [ "$ff_major" -ge "$MIN_FIREFOX" ]; then
          ok "Firefox $ff_version (need $MIN_FIREFOX or newer)"
        else
          fail "Firefox $ff_version is too old (need $MIN_FIREFOX or newer)"
        fi ;;
    esac
    # --show-permissions prints the permissions in force after app metadata
    # and system-wide and per-user overrides have been merged. Restrict the
    # match to [Session Bus Policy]; "own" includes "talk".
    if ! permissions=$(LC_ALL=C flatpak info --show-permissions "$FF_APP" 2>/dev/null); then
      fail "could not read Firefox Flatpak permissions (flatpak info --show-permissions $FF_APP failed)"
    elif printf '%s\n' "$permissions" | awk -v key="$PROXY_BUS" '
      { sub(/\r$/, "") }
      /^\[/ { in_session = ($0 == "[Session Bus Policy]"); next }
      in_session && ($0 == key "=talk" || $0 == key "=own") { found = 1 }
      END { exit(found ? 0 : 1) }
    '; then
      ok "Firefox may talk to $PROXY_BUS"
    else
      fail "Firefox lacks the D-Bus permission (run: flatpak override --user --talk-name=$PROXY_BUS $FF_APP)"
    fi
  else
    fail "Firefox Flatpak not installed ($FF_APP)"
  fi
fi

# Check the D-Bus activation service file first (works on every distro and for
# source/NixOS installs), then fall back to rpm, dpkg and pacman.
have_pkg_tool=0
proxy_installed=0
old_ifs=$IFS
IFS=:
set -f
# shellcheck disable=SC2086
for data_dir in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
  [ -n "$data_dir" ] || continue
  if [ -f "$data_dir/dbus-1/services/$PROXY_BUS.service" ]; then
    proxy_installed=1
    break
  fi
done
set +f
IFS=$old_ifs
if [ "$proxy_installed" -eq 0 ] && command -v rpm >/dev/null 2>&1; then
  have_pkg_tool=1
  rpm -q "$PROXY_PKG" >/dev/null 2>&1 && proxy_installed=1
fi
if [ "$proxy_installed" -eq 0 ] && command -v dpkg >/dev/null 2>&1; then
  have_pkg_tool=1
  dpkg -s "$PROXY_PKG" >/dev/null 2>&1 && proxy_installed=1
fi
if [ "$proxy_installed" -eq 0 ] && command -v pacman >/dev/null 2>&1; then
  have_pkg_tool=1
  pacman -Q "$PROXY_PKG" >/dev/null 2>&1 && proxy_installed=1
fi
if [ "$proxy_installed" -eq 1 ]; then
  ok "$PROXY_PKG installed on the host"
elif [ "$have_pkg_tool" -eq 1 ]; then
  fail "$PROXY_PKG is not installed on the host (see the README, 'Set up the host proxy')"
else
  warn "cannot check whether $PROXY_PKG is installed (no D-Bus service file, rpm, dpkg or pacman)"
fi

pref_found=0
active_profile=
profile_warning=
tab=$(printf '\t')
# Firefox 67+ records a dedicated default under [Install<hash>]. The old
# ProfileN Default=1 marker is only a fallback for legacy profiles.ini files.
for profile_root in \
  "$home_dir/.var/app/$FF_APP/config/mozilla/firefox" \
  "$home_dir/.var/app/$FF_APP/.mozilla/firefox"; do
  [ -f "$profile_root/profiles.ini" ] || continue
  profile_info=$(awk -F= '
    { sub(/\r$/, "") }
    function trim(s) {
      sub(/^[ \t]+/, "", s)
      sub(/[ \t]+$/, "", s)
      return s
    }
    function emit_legacy() {
      if (section ~ /^Profile[0-9]+$/ && is_default == "1" && path != "") {
        legacy_count++
        legacy_path=path
        legacy_relative=relative
      }
    }
    /^\[/ {
      if (section != "") {
        if (section ~ /^Profile[0-9]+$/) emit_legacy()
      }
      section=$0
      sub(/^\[/, "", section)
      sub(/\]$/, "", section)
      if (section ~ /^Install[^]]+$/) install_sections++
      path=""
      relative="1"
      is_default="0"
      next
    }
    /=/ {
      key=trim($1)
      value=$0
      sub(/^[^=]*=/, "", value)
      value=trim(value)
      if (section ~ /^Profile[0-9]+$/) {
        if (key == "Path") path=value
        else if (key == "IsRelative") relative=value
        else if (key == "Default" && value == "1") is_default="1"
      } else if (section ~ /^Install[^]]+$/) {
        if (key == "Default" && value != "") install_path=value
      }
    }
    END {
      if (section ~ /^Profile[0-9]+$/) emit_legacy()
      if (install_sections == 1 && install_path != "")
        printf "install\t%s\n", install_path
      else if (install_sections == 1)
        print "missing-install-default\t"
      else if (install_sections > 1)
        print "ambiguous-install\t"
      else if (legacy_count == 1)
        printf "legacy\t%s\t%s\n", legacy_relative, legacy_path
      else if (legacy_count > 1)
        print "ambiguous-legacy\t"
    }
  ' "$profile_root/profiles.ini")
  case "$profile_info" in
    install"$tab"*)
      profile_path=${profile_info#*"$tab"}
      if [ -n "$profile_path" ]; then
        case "$profile_path" in
          /*) active_profile=$profile_path ;;
          *) active_profile="$profile_root/$profile_path" ;;
        esac
      fi
      break ;;
    legacy"$tab"*)
      profile_relative=${profile_info#*"$tab"}
      profile_relative=${profile_relative%%"$tab"*}
      profile_path=${profile_info##*"$tab"}
      if [ "$profile_relative" = "0" ]; then
        active_profile=$profile_path
      else
        active_profile="$profile_root/$profile_path"
      fi
      break ;;
    ambiguous-install"$tab"*)
      profile_warning="multiple Firefox installation sections found; cannot identify the Flatpak installation's profile"
      break ;;
    missing-install-default"$tab"*)
      profile_warning="Firefox installation section has no default profile"
      break ;;
    ambiguous-legacy"$tab"*)
      profile_warning="multiple legacy Firefox defaults found; cannot identify the default profile"
      break ;;
    *)
      profile_warning="could not identify a default Firefox profile"
      break ;;
  esac
done
if [ -n "$profile_warning" ]; then
  warn "$profile_warning; could not check $PREF"
elif [ -n "$active_profile" ] && [ -d "$active_profile" ]; then
  # Firefox applies user.js after prefs.js, so a value in user.js wins. Within
  # one file the last assignment wins.
  pref_value=
  pref_source=
  for prefs in "$active_profile/user.js" "$active_profile/prefs.js"; do
    [ -f "$prefs" ] || continue
    pref_value=$(grep -F "\"$PREF\"" "$prefs" |
      sed -n 's/^[[:space:]]*user_pref([[:space:]]*"[^"]*"[[:space:]]*,[[:space:]]*\([^)[:space:]]*\)[[:space:]]*).*/\1/p' |
      tail -n 1)
    if [ -n "$pref_value" ]; then
      pref_source=${prefs##*/}
      break
    fi
  done
  # Like the other widget.use-xdg-desktop-portal.* preferences:
  # 0 = never, 1 = always, 2 = auto-detect (recommended).
  [ "$pref_value" = 2 ] && pref_found=1
  pref_fix='set it to 2 in about:config, then restart Firefox'
  [ "$pref_source" = user.js ] && pref_fix='change or remove the line in user.js, then restart Firefox'
  if [ "$pref_found" -eq 1 ]; then
    ok "Firefox preference $PREF is set to 2 in the default profile"
  elif [ "$pref_value" = 1 ]; then
    ok "Firefox preference $PREF is 1 (always use the proxy) in the default profile; 2 (auto-detect) is recommended"
  elif [ "$pref_value" = 0 ]; then
    fail "Firefox preference $PREF is 0 (disabled) in $pref_source of the default profile ($pref_fix)"
  elif [ -n "$pref_value" ]; then
    warn "Firefox preference $PREF has an unexpected value ($pref_value) in $pref_source of the default profile ($pref_fix)"
  else
    warn "could not confirm $PREF is 2 in the default Firefox profile (check its effective value in about:config, then restart Firefox)"
  fi
else
  warn "could not identify or locate the default Firefox Flatpak profile; could not check $PREF"
fi

manifest="$home_dir/.mozilla/native-messaging-hosts/$HOST_NAME.json"
if [ ! -f "$manifest" ]; then
  fail "manifest missing: $manifest (run: sh ./install.sh --apply)"
else
  ok "manifest present: $manifest"
  [ -L "$manifest" ] && warn "manifest is a symlink: $manifest"
  host_path=
  manifest_usable=0
  if command -v python3 >/dev/null 2>&1; then
    rc=0
    host_path=$(python3 -I - "$manifest" "$EXT_ID" "$HOST_NAME" 2>/dev/null <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        data = json.load(f)
except Exception:
    sys.exit(2)
if not isinstance(data, dict):
    sys.exit(4)
if data.get("name") != sys.argv[3] or data.get("type") != "stdio":
    sys.exit(5)
allowed = data.get("allowed_extensions")
if not isinstance(allowed, list) or sys.argv[2] not in allowed:
    sys.exit(3)
path = data.get("path", "")
if not isinstance(path, str):
    sys.exit(6)
print(path)
PY
) || rc=$?
    case "$rc" in
      0)
        ok "manifest is valid JSON and lists $EXT_ID"
        manifest_usable=1 ;;
      2) fail "manifest is not valid JSON" ;;
      3) fail "manifest does not list the extension $EXT_ID" ;;
      4) fail "manifest JSON root must be an object" ;;
      5) fail "manifest must have name \"$HOST_NAME\" and type \"stdio\"" ;;
      6) fail "manifest \"path\" must be a string" ;;
      *) fail "manifest could not be checked" ;;
    esac
  else
    warn 'python3 not found; manifest JSON not validated'
    host_path=$(sed -n 's/^[[:space:]]*"path":[[:space:]]*"\([^"]*\)".*/\1/p' "$manifest" | head -n 1)
    if grep -Fq "\"$EXT_ID\"" "$manifest"; then
      ok "manifest lists $EXT_ID"
      manifest_usable=1
    else
      fail "manifest does not list the extension $EXT_ID"
    fi
  fi
  if [ "$manifest_usable" -eq 1 ]; then
    if [ -z "$host_path" ]; then
      fail 'manifest has no wrapper path'
    else
      case "$host_path" in
        /*)
          if [ -f "$host_path" ] && [ -x "$host_path" ]; then
            ok "wrapper exists and is executable: $host_path"
            [ -L "$host_path" ] && warn "wrapper is a symlink: $host_path"
          else
            fail "wrapper missing, not a regular file, or not executable: $host_path"
          fi ;;
        *) fail "manifest wrapper path must be absolute: $host_path" ;;
      esac
    fi
  fi
fi

helper="$home_dir/.local/bin/fdm-add"
if [ -x "$helper" ]; then
  ok "fdm-add helper present: $helper"
else
  warn "fdm-add helper not found or not executable: $helper (only needed for fdm-add: links)"
fi
desktop="$home_dir/.local/share/applications/fdm-add.desktop"
if [ -f "$desktop" ]; then
  ok "fdm-add desktop entry present: $desktop"
else
  warn "fdm-add desktop entry not found: $desktop (only needed for fdm-add: links)"
fi

printf '\n%s failure(s), %s warning(s).\n' "$fails" "$warns"
if [ "$fails" -gt 0 ]; then
  exit 1
fi
