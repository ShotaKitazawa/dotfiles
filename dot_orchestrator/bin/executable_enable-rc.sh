#!/usr/bin/env bash
# Usage: enable-rc.sh PID
set -euo pipefail
. "$(dirname "$0")/lib.sh"

pid=${1:?usage: enable-rc.sh PID}
# A second /remote-control opens a menu instead of doing nothing.
rc_on "$pid" && { echo "already on"; exit 0; }

[ "$(jq -r .status "$HOME/.claude/sessions/$pid.json")" = idle ] || die "session $pid is not idle"
pane=$(pane_map | jq -c --argjson p "$pid" 'select(.pid == $p)' | head -n 1)
[ -n "$pane" ] || die "session $pid is not running in a Rex pane"

send_line "$(jq -r .session_id <<<"$pane")" "$(jq -r .block_id <<<"$pane")" /remote-control
for _ in $(seq 20); do
  rc_on "$pid" && { echo "enabled"; exit 0; }
  sleep 1
done
die "Remote Control did not turn on; inspect the pane"
