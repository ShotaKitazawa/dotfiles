#!/usr/bin/env bash
# Entry point for the LaunchAgent: heal labels left stale while this was down, then listen.
set -u
rex_bin=${REX_BIN:-rex}
# Starting the server is not this script's job; launchd retries until it is up.
rex=("$rex_bin" --autostart=false)
dir=$(cd "$(dirname "$0")" && pwd)

# The server may still be starting after login; launchd restarts this script until it answers.
sessions=$("${rex[@]}" do -e 'local r = rex.call("session.list"); local out = {}; for _, s in ipairs(r.sessions) do out[#out + 1] = s.session_id end; return out' --json) || exit 1
for id in $(echo "$sessions" | tr -d '[]," '); do
  "${rex[@]}" -s "$id" do "$dir/zoom-marker.lua" once=true >/dev/null 2>&1 || true
done

exec "${rex[@]}" do "$dir/zoom-marker.lua" --all
