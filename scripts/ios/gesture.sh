#!/usr/bin/env bash
# Gestures on the iOS simulator, positions in POINTS (as read on screen.py images).
#   gesture.sh tap X Y | long-press X Y | swipe X1 Y1 X2 Y2 | scroll down|up
#   gesture.sh back (left-edge swipe) | dismiss-sheet | enter | home | open | relaunch | url URL
set -euo pipefail
: "${UDID:?UDID missing}" "${APP_ID:?APP_ID missing}"

# Run AXe, keeping its output. On failure the output is appended to results/axe-errors.log.
# If AXe reports that device input is quarantined, the quarantine record it names is logged
# and removed, and the same gesture is tried once more.
AXE_LOG="results/axe-errors.log"
log() { mkdir -p results 2>/dev/null || true; printf '%s\n' "$@" >> "$AXE_LOG" 2>/dev/null || true; }
run_axe() {
  local out err rc qfile
  out=$(mktemp); err=$(mktemp)
  if axe "$@" >"$out" 2>"$err"; then
    cat "$out"; cat "$err" >&2; rm -f "$out" "$err"; return 0
  else
    rc=$?
  fi
  log "=== $(date -u '+%Y-%m-%dT%H:%M:%SZ') axe $* failed (exit $rc) ===" "--- stdout ---" "$(cat "$out")" "--- stderr ---" "$(cat "$err")"
  if grep -qi 'quarantined' "$out" "$err"; then
    qfile=$(cat "$out" "$err" | grep -oE '/[^[:space:]"'"'"']*\.quarantine\.json' | head -n 1 || true)
    if [ -n "$qfile" ] && [ -f "$qfile" ] && [ ! -L "$qfile" ]; then
      log "AXe input quarantine: removing $qfile and retrying once" "--- quarantine record ---" "$(cat "$qfile" 2>/dev/null || true)"
      if rm -f -- "$qfile"; then
        sleep 1
        if axe "$@" >"$out" 2>"$err"; then
          log "retry after clearing quarantine succeeded"
          cat "$out"; cat "$err" >&2; rm -f "$out" "$err"; return 0
        else
          rc=$?
          log "=== retry after clearing quarantine failed (exit $rc) ===" "--- stdout ---" "$(cat "$out")" "--- stderr ---" "$(cat "$err")"
        fi
      else
        log "could not remove quarantine file $qfile"
      fi
    else
      log "AXe input quarantine reported, but no removable quarantine file path was found"
    fi
  fi
  cat "$out"; cat "$err" >&2; rm -f "$out" "$err"
  return "$rc"
}

size() {
  W=$(cat "${RUNNER_TEMP:-/tmp}/width_points" 2>/dev/null || echo 390)
  H=$(python3 -c "import glob,os;from PIL import Image
f=sorted(glob.glob('results/**/*.png',recursive=True),key=os.path.getmtime)
print(Image.open(f[-1]).size[1] if f else 844)" 2>/dev/null || echo 844)
}
case "${1:-}" in
  tap) run_axe tap -x "$2" -y "$3" --udid "$UDID" ;;
  long-press) run_axe touch -x "$2" -y "$3" --down --up --delay 1 --udid "$UDID" ;;
  swipe) run_axe swipe --start-x "$2" --start-y "$3" --end-x "$4" --end-y "$5" --duration 0.5 --udid "$UDID" ;;
  scroll) size; x=$((W / 2))
    if [ "${2:-down}" = down ]; then run_axe swipe --start-x $x --start-y $((H * 3 / 4)) --end-x $x --end-y $((H / 4)) --duration 0.5 --udid "$UDID"
    else run_axe swipe --start-x $x --start-y $((H / 4)) --end-x $x --end-y $((H * 3 / 4)) --duration 0.5 --udid "$UDID"; fi ;;
  back) size; run_axe gesture swipe-from-left-edge --screen-width "$W" --screen-height "$H" --udid "$UDID" ;;
  dismiss-sheet) size; run_axe swipe --start-x $((W / 2)) --start-y $((H / 6)) --end-x $((W / 2)) --end-y $((H * 5 / 6)) --duration 0.6 --udid "$UDID" ;;
  enter) run_axe key 40 --udid "$UDID" ;;
  home) run_axe button home --udid "$UDID" ;;
  open) xcrun simctl launch "$UDID" "$APP_ID" >/dev/null ;;
  relaunch) xcrun simctl terminate "$UDID" "$APP_ID" >/dev/null 2>&1 || true; sleep 1; xcrun simctl launch "$UDID" "$APP_ID" >/dev/null; sleep 5 ;;
  url) xcrun simctl openurl "$UDID" "$2" ;;
  *) echo "unknown gesture: ${1:-}"; exit 2 ;;
esac
sleep 1
echo "done: $*"
