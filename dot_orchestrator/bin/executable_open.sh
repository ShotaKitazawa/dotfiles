#!/usr/bin/env bash
# Creates the orchestrator workspace if needed, keeps it first, and prints its session ID.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

label=orchestrator
home="$HOME/.orchestrator"

sid=$(session_id_by_label "$label")
if [ -z "$sid" ]; then
  created=$(rex new "$label" -c "$home" --window "$label" --json)
  sid=$(jq -r .session_id <<<"$created")
  bid=$(jq -r '.initial_windows[0].block_ids[0]' <<<"$created")
  sleep 2
else
  bid=$(rex block ls -s "$sid" --json | jq -r '.blocks[0].block_id')
fi

# Restart Claude only when the pane has dropped back to its shell.
fg=$(rex block call -s "$sid" -b "$bid" process | jq -r '.foreground.name // empty')
case $fg in
  zsh | bash) send_line "$sid" "$bid" "cd ~/.orchestrator && claude -n $label" ;;
esac

first=$(rex ls --json | jq -r '.sessions[0].session_id')
if [ "$first" != "$sid" ]; then
  rex api call -s "$sid" session.move "$(jq -nc --arg s "$sid" --arg f "$first" '{session_id: $s, before_session_id: $f}')" >/dev/null
fi

echo "$sid"
