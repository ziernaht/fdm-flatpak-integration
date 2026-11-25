#!/bin/sh
# Read-only diagnostics for the FDM Flatpak integration.
# Changes nothing: it only reads files and runs read-only flatpak/rpm queries.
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

  if flatpak info "$FF_APP" >/dev/null 2>&1; then
    ok "Firefox Flatpak installed ($FF_APP)"
    ff_version=$(flatpak info "$FF_APP" 2>/dev/null | sed -n 's/^[[:space:]]*Version:[[:space:]]*//p' | head -n 1)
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
    # and system-wide and per-user overrides have been merged.
    if permissions=$(flatpak info --show-permissions "$FF_APP" 2>/dev/null) &&
       printf '%s\n' "$permissions" | grep -Fxq "$PROXY_BUS=talk"; then
      ok "Firefox may talk to $PROXY_BUS"
    else
      fail "Firefox lacks the D-Bus permission (run: flatpak override --user --talk-name=$PROXY_BUS $FF_APP)"
    fi
  else
    fail "Firefox Flatpak not installed ($FF_APP)"
  fi
fi

if command -v rpm >/dev/null 2>&1; then
  if rpm -q "$PROXY_PKG" >/dev/null 2>&1; then
    ok "$PROXY_PKG installed on the host"
  else
    fail "$PROXY_PKG is not installed on the host (see the README, 'Set up the host proxy')"
  fi
elif command -v dpkg >/dev/null 2>&1; then
  if dpkg -s "$PROXY_PKG" >/dev/null 2>&1; then
    ok "$PROXY_PKG installed on the host"
  else
    fail "$PROXY_PKG is not installed on the host"
  fi
else
  warn "cannot check whether $PROXY_PKG is installed (no rpm or dpkg)"
fi

pref_found=0
active_profile=
tab=$(printf '\t')
# Use profiles.ini to inspect only Firefox's default profile. Searching every
# directory can report OK because an unused profile has a stale preference.
for profile_root in \
  "$HOME/.var/app/$FF_APP/config/mozilla/firefox" \
  "$HOME/.var/app/$FF_APP/.mozilla/firefox"; do
  [ -f "$profile_root/profiles.ini" ] || continue
  profile_info=$(awk -F= '
    function emit_profile() {
      if (!found && section ~ /^Profile[0-9]+$/ && is_default == "1" && path != "") {
        printf "%s\t%s\n", relative, path
        found=1
      }
    }
    /^\[/ {
      if (section != "") emit_profile()
      section=$0
      sub(/^\[/, "", section)
      sub(/\]$/, "", section)
      path=""
      relative="1"
      is_default="0"
      next
    }
    section ~ /^Profile[0-9]+$/ {
      key=$1
      gsub(/^[ \t]+|[ \t]+$/, "", key)
      value=$0
      sub(/^[^=]*=/, "", value)
      sub(/^[ \t]+/, "", value)
      sub(/[ \t]+$/, "", value)
      if (key == "Path") path=value
      else if (key == "IsRelative") relative=value
      else if (key == "Default" && value == "1") is_default="1"
    }
    END { if (section != "") emit_profile() }
  ' "$profile_root/profiles.ini")
  if [ -n "$profile_info" ]; then
    profile_relative=${profile_info%%"$tab"*}
    profile_path=${profile_info#*"$tab"}
    if [ "$profile_relative" = "0" ]; then
      active_profile=$profile_path
    else
      active_profile="$profile_root/$profile_path"
    fi
    break
  fi
done
if [ -n "$active_profile" ] && [ -d "$active_profile" ]; then
  for prefs in "$active_profile/prefs.js" "$active_profile/user.js"; do
    [ -f "$prefs" ] || continue
    if grep -Fq "\"$PREF\", 2)" "$prefs"; then
      pref_found=1
    fi
  done
  if [ "$pref_found" -eq 1 ]; then
    ok "Firefox preference $PREF is set to 2 in the default profile"
  else
    warn "could not confirm $PREF is 2 in the default Firefox profile (check its effective value in about:config, then restart Firefox)"
  fi
else
  warn "could not identify or locate the default Firefox Flatpak profile; could not check $PREF"
fi

manifest="$HOME/.mozilla/native-messaging-hosts/$HOST_NAME.json"
if [ ! -f "$manifest" ]; then
  fail "manifest missing: $manifest (run: sh ./install.sh --apply)"
else
  ok "manifest present: $manifest"
  host_path=
  manifest_usable=0
  if command -v python3 >/dev/null 2>&1; then
    rc=0
    host_path=$(python3 -I - "$manifest" "$EXT_ID" 2>/dev/null <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        data = json.load(f)
except Exception:
    sys.exit(2)
print(data.get("path", ""))
sys.exit(0 if sys.argv[2] in data.get("allowed_extensions", []) else 3)
PY
) || rc=$?
    case "$rc" in
      0)
        ok "manifest is valid JSON and lists $EXT_ID"
        manifest_usable=1 ;;
      2) fail "manifest is not valid JSON" ;;
      3) fail "manifest does not list the extension $EXT_ID" ;;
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
    elif [ -f "$host_path" ] && [ -x "$host_path" ]; then
      ok "wrapper exists and is executable: $host_path"
    else
      fail "wrapper missing, not a regular file, or not executable: $host_path"
    fi
  fi
fi

helper="$HOME/.local/bin/fdm-add"
if [ -x "$helper" ]; then
  ok "fdm-add helper present: $helper"
else
  warn "fdm-add helper not found or not executable: $helper (only needed for fdm-add: links)"
fi

printf '\n%s failure(s), %s warning(s).\n' "$fails" "$warns"
if [ "$fails" -gt 0 ]; then
  exit 1
fi
