#!/usr/bin/env bash
# Windowed full screen for Rex: fill the screen below the menu bar and hide the Dock meanwhile.
# usage: fullscreen.sh toggle|enter|exit|reset|reconcile
#
# Why not native full screen: it creates a Space and hides the menu bar.
# Why not an in-memory flag: it desyncs on config reload; the state file is the source of truth.
# Why one blocking osascript: each System Events round trip costs ~90ms, so only the window move blocks
# and the Dock is set (and verified) in a detached process.
set -u

state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/rex-dotfiles
state=$state_dir/fullscreen.env
want_file=$state_dir/fullscreen.dock-want
# Survives a lost or corrupted state file: a Dock seen visible is the only trustworthy "original".
baseline=$state_dir/fullscreen.dock-baseline
tol=4

# Serializes toggles and the detached refit: overlapping runs saved a half-resized frame as the "original".
lock=$state_dir/lock.d
lock_acquire() {
  local age
  mkdir -p "$state_dir"
  for _ in $(seq 150); do
    if mkdir "$lock" 2>/dev/null; then return 0; fi
    # Critical sections last well under a second, so an old lock belongs to a process that died.
    age=$(( $(date +%s) - $(stat -f %m "$lock" 2>/dev/null || date +%s) ))
    if [ "$age" -gt 5 ]; then rm -rf "$lock"; fi
    sleep 0.02
  done
  return 1
}
lock_release() { rm -rf "$lock"; }

dock_apply() { # true|false [refit "x y w h"] ; detached: set now, verify later, restart the Dock as a last resort
  local want=$1 refit=${2:-}
  mkdir -p "$state_dir"
  echo "$want" >"$want_file"
  (
    getdock() { osascript -e 'tell application "System Events" to get autohide of dock preferences' 2>/dev/null; }
    ok=
    for _ in 1 2 3; do
      # A newer request owns the Dock now; do not fight it.
      [ "$(cat "$want_file" 2>/dev/null)" = "$want" ] || exit 0
      osascript -e "tell application \"System Events\" to set autohide of dock preferences to $want" >/dev/null 2>&1
      if [ -n "$refit" ]; then
        # macOS clamps a resize to the visible frame, so grow into the Dock's space once it is gone.
        for _ in $(seq 20); do
          [ "$(osascript -l JavaScript -e 'ObjC.import("AppKit"); Math.round($.NSScreen.screens.objectAtIndex(0).visibleFrame.origin.y)' 2>/dev/null)" = 0 ] && break
          sleep 0.05
        done
        if lock_acquire; then
          # shellcheck disable=SC2086
          [ -f "$state" ] && [ "$(cat "$want_file" 2>/dev/null)" = "$want" ] && win_set $refit
          lock_release
        fi
      fi
      sleep 0.3
      [ "$(getdock)" = "$want" ] && { ok=1; break; }
    done
    [ -n "$ok" ] && exit 0
    [ "$(cat "$want_file" 2>/dev/null)" = "$want" ] || exit 0
    defaults write com.apple.dock autohide -bool "$want" && killall Dock
  ) </dev/null >/dev/null 2>&1 &
  disown 2>/dev/null || true
}

# Prints "orig_x orig_y orig_w orig_h full_x full_y full_w full_h was_full" for the focused Rex window.
# The window is moved later, once the Dock is gone: macOS clamps a resize to the visible frame, and moving
# first made the window grow twice.
win_probe() {
  osascript -l JavaScript -e '
function run() {
  ObjC.import("AppKit");
  const win = Application("System Events").processes.byName("Rex").windows[0];
  const p = win.position(), z = win.size();
  const s = $.NSScreen.screens.objectAtIndex(0), f = s.frame, v = s.visibleFrame;
  const top = Math.round(f.size.height - (v.origin.y + v.size.height));
  const fw = Math.round(f.size.width), fh = Math.round(f.size.height) - top;
  const cur = [p[0], p[1], z[0], z[1]].map(Math.round);
  // A half-grown window (clamped by a visible Dock) must not be recorded as the original.
  const near = Math.abs(cur[0]) <= 4 && Math.abs(cur[1] - top) <= 4 && Math.abs(cur[2] - fw) <= 4 && cur[3] >= fh - 150;
  const orig = near ? [fw / 8, top + fh / 8, fw * 3 / 4, fh * 3 / 4].map(Math.round) : cur;
  return orig.concat([0, top, fw, fh, near ? "1" : "0"]).join(" ");
}' 2>/dev/null
}

# Waits (at most ~1.5s) until the Dock has left the visible frame.
wait_dock_gone() {
  for _ in $(seq 20); do
    [ "$(osascript -l JavaScript -e 'ObjC.import("AppKit"); Math.round($.NSScreen.screens.objectAtIndex(0).visibleFrame.origin.y)' 2>/dev/null)" = 0 ] && return 0
    sleep 0.02
  done
  return 1
}

win_set() { # x y w h
  osascript -l JavaScript -e '
function run(a) {
  const win = Application("System Events").processes.byName("Rex").windows[0];
  win.position = [+a[0], +a[1]]; win.size = [+a[2], +a[3]]; win.position = [+a[0], +a[1]];
}' "$@" >/dev/null 2>&1
}

win_frame() { # "x y w h"
  osascript -l JavaScript -e '
function run() {
  const win = Application("System Events").processes.byName("Rex").windows[0];
  return win.position().concat(win.size()).map(Math.round).join(" ");
}' 2>/dev/null
}

near() { # "x y w h" "x y w h"
  awk -v a="$1" -v b="$2" -v t="$tol" 'BEGIN {
    split(a, A, " "); split(b, B, " ")
    for (i = 1; i <= 4; i++) { d = A[i] - B[i]; if (d < 0) d = -d; if (d > t) exit 1 }
  }'
}

enter() {
  local orig_dock out tmp
  # A stale record keeps the original Dock value so a hidden Dock is never saved as "original".
  if [ -f "$state" ]; then
    # shellcheck disable=SC1090
    . "$state"; orig_dock=$dock
  elif [ -f "$baseline" ]; then
    # A hidden Dock with no record is a leftover from an interrupted run, not the user's preference.
    orig_dock=$(cat "$baseline")
  else
    [ "$(defaults read com.apple.dock autohide 2>/dev/null)" = 1 ] && orig_dock=true || orig_dock=false
    [ "$orig_dock" = false ] && echo false >"$baseline"
  fi
  # Start hiding the Dock now; its animation overlaps with reading the window frame.
  dock_apply true
  if ! out=$(win_probe) || [ -z "$out" ]; then
    echo "fullscreen: no Rex window or Accessibility not granted" >&2
    dock_apply "$orig_dock"
    return 1
  fi
  read -r ox oy ow oh fx fy fw fh wasfull <<<"$out"
  # A stale record already holds the real original; the frame we just read belongs to the full-screen window.
  if [ "$wasfull" = 1 ] && [ -n "${orig:-}" ]; then read -r ox oy ow oh <<<"$orig"; fi
  mkdir -p "$state_dir"
  printf 'dock=%s\norig="%s %s %s %s"\nfull="%s %s %s %s"\n' "$orig_dock" "$ox" "$oy" "$ow" "$oh" "$fx" "$fy" "$fw" "$fh" >"$state"
  wait_dock_gone
  win_set "$fx" "$fy" "$fw" "$fh"
}

leave() {
  # shellcheck disable=SC1090
  . "$state"
  dock_apply "$dock"
  # shellcheck disable=SC2086
  win_set $orig
  rm -f "$state"
}

reset() {
  # Without any record the Dock is not ours to touch; guessing "false" would break users who keep autohide on.
  if [ -f "$state" ]; then
    # shellcheck disable=SC1090
    . "$state"
    dock_apply "$dock"
    rm -f "$state"
  elif [ -f "$baseline" ]; then
    dock_apply "$(cat "$baseline")"
  fi
}

if [ "${1:-toggle}" != reconcile ] || [ -f "$state" ]; then
  lock_acquire || { echo "fullscreen: busy" >&2; exit 1; }
  trap lock_release EXIT
fi

case "${1:-toggle}" in
  # A recorded state means "go back": it stays correct when the window was closed or moved by hand.
  toggle) if [ -f "$state" ]; then leave; else enter; fi ;;
  enter)  enter ;;
  exit)   if [ -f "$state" ]; then leave; fi ;;
  reset)  reset ;;
  reconcile)
    [ -f "$state" ] || exit 0
    # shellcheck disable=SC1090
    . "$state"
    cur=$(win_frame)
    # No window or a frame that no longer matches both mean the Dock must be given back.
    if [ -z "$cur" ] || ! near "$cur" "$full"; then reset; fi ;;
  *) echo "usage: $0 toggle|enter|exit|reset|reconcile" >&2; exit 2 ;;
esac
