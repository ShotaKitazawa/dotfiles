#!/usr/bin/env bash
# One JSON object per running Claude Code session. Read-only.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

panes=$(pane_map | jq -s .)

claude agents --json | jq -c '.[]' | while read -r agent; do
  pid=$(jq -r .pid <<<"$agent")
  sid=$(jq -r .sessionId <<<"$agent")
  rc=false
  rc_on "$pid" && rc=true
  log=$(find "$HOME/.claude/projects" -maxdepth 2 -name "$sid.jsonl" | head -n 1)
  recent='{}'
  if [ -n "$log" ]; then
    recent=$(tail -n 400 "$log" | jq -Rsc '
      [split("\n")[] | fromjson? | select(.isSidechain != true and .isMeta != true)] as $e
      | def text: .message.content | if type == "string" then . else [.[]? | select(.type == "text") | .text] | join(" ") end;
      def last_of($t): [$e[] | select(.type == $t) | text | select(length > 0)] | last // "" | .[0:300];
      {last_user: last_of("user"), last_assistant: last_of("assistant")}')
  fi
  jq -c --argjson rc "$rc" --arg log "$log" --argjson recent "$recent" --argjson panes "$panes" \
    '. as $a | {pid, name, status, cwd, remote_control: $rc, log: $log}
     + $recent
     + (first($panes[] | select(.pid == $a.pid) | {workspace, session_id, block_id}) // {})' <<<"$agent"
done
