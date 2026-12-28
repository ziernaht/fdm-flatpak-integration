#!/bin/sh
# Runs notification-watcher/fdm-notify-close on a private D-Bus session bus
# against a fake notification server. Skips when the tools are unavailable.
# PYTHON selects the interpreter (default: python3); it needs PyGObject.
# Set FDM_NOTIFY_TEST_REQUIRED=1 to fail instead of skipping (used in CI).
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
python=${PYTHON:-python3}

if [ -z "${FDM_NOTIFY_TEST_INNER:-}" ]; then
  # Syntax check without writing __pycache__ into the repository.
  "$python" -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' \
    "$root/notification-watcher/fdm-notify-close"
  if ! command -v dbus-run-session >/dev/null 2>&1 || ! command -v gdbus >/dev/null 2>&1 ||
     ! "$python" -c 'from gi.repository import Gio' >/dev/null 2>&1; then
    if [ -n "${FDM_NOTIFY_TEST_REQUIRED:-}" ]; then
      echo 'notification watcher test needs dbus-run-session, gdbus and PyGObject' >&2
      exit 1
    fi
    echo 'SKIP: notification watcher test needs dbus-run-session, gdbus and PyGObject'
    exit 0
  fi
  FDM_NOTIFY_TEST_INNER=1 exec dbus-run-session -- sh "$0"
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/fdm-notify-test.XXXXXX")
pids=
cleanup() {
  for pid in $pids; do kill "$pid" 2>/dev/null || true; done
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

wait_for() {  # file pattern
  i=0
  until grep -q "$2" "$1" 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -gt 100 ]; then
      echo "timed out waiting for '$2' in $1" >&2
      cat "$1" >&2 || true
      exit 1
    fi
    sleep 0.1
  done
}

"$python" "$root/tests/fake-notification-server.py" > "$tmp/server.log" 2>&1 &
pids="$pids $!"
wait_for "$tmp/server.log" READY

FDM_NOTIFY_CLOSE_DELAY_MS=1000 "$python" "$root/notification-watcher/fdm-notify-close" > "$tmp/watcher.log" 2>&1 &
watcher=$!
pids="$pids $watcher"
wait_for "$tmp/watcher.log" 'closing after 1000 ms'

notify() {  # app replaces_id
  gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify \
    "$1" "$2" '' 'Test' 'Body' '[]' '{}' 60000 >/dev/null
}

notify 'Free Download Manager' 0   # id 1
notify 'Other App' 0               # id 2: must never be closed
sleep 0.5
notify 'Free Download Manager' 1   # replacing id 1 restarts its timer
wait_for "$tmp/server.log" '^CLOSE 1 '
sleep 1.3                          # past any timer that could close id 2

kill -0 "$watcher"
if grep -q '^CLOSE 2 ' "$tmp/server.log"; then
  echo 'watcher closed a notification from another application' >&2
  exit 1
fi
test "$(grep -c '^CLOSE 1 ' "$tmp/server.log")" -eq 1
# The close must follow the replacement by the delay, not the first Notify.
replaced=$(awk '$1 == "NOTIFY" && $2 == 1 { t = $3 } END { print t }' "$tmp/server.log")
closed=$(awk '$1 == "CLOSE" && $2 == 1 { print $3 }' "$tmp/server.log")
elapsed=$((closed - replaced))
if [ "$elapsed" -lt 900 ] || [ "$elapsed" -gt 2500 ]; then
  echo "unexpected close delay after replacement: ${elapsed} ms" >&2
  cat "$tmp/server.log" >&2
  exit 1
fi

# Concurrent FDM notifications are both closed, and an early CloseNotification
# (emitting NotificationClosed) cancels the watcher's timer so it is not sent twice.
notify 'Free Download Manager' 0   # id 3: closed manually before the delay
notify 'Free Download Manager' 0   # id 4: closed by the watcher
notify 'Free Download Manager' 0   # id 5: closed by the watcher
gdbus call --session --dest org.freedesktop.Notifications \
  --object-path /org/freedesktop/Notifications \
  --method org.freedesktop.Notifications.CloseNotification 3 >/dev/null
wait_for "$tmp/server.log" '^CLOSE 4 '
wait_for "$tmp/server.log" '^CLOSE 5 '
sleep 0.5
test "$(grep -c '^CLOSE 3 ' "$tmp/server.log")" -eq 1

# Invalid and out-of-range delays fall back to the default and are reported.
for bad_delay in abc 50 999999; do
  FDM_NOTIFY_CLOSE_DELAY_MS="$bad_delay" "$python" "$root/notification-watcher/fdm-notify-close" > "$tmp/invalid-$bad_delay.log" 2>&1 &
  pids="$pids $!"
  wait_for "$tmp/invalid-$bad_delay.log" 'closing after 5000 ms'
  grep -F "ignoring invalid FDM_NOTIFY_CLOSE_DELAY_MS='$bad_delay'" "$tmp/invalid-$bad_delay.log" >/dev/null
done

echo 'All notification watcher tests passed.'
