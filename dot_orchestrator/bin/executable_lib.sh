# shellcheck shell=bash
rex_bin="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
export PATH="$HOME/.local/bin:$HOME/.local/share/aquaproj-aqua/bin:/opt/homebrew/bin:$PATH:$rex_bin"

die() { echo "$*" >&2; exit 1; }

session_id_by_label() {
  rex ls --json | jq -r --arg l "$1" 'first(.sessions[] | select(.label == $l) | .session_id) // empty'
}

# The claude process is the pane's foreground, or an ancestor of it while a tool runs.
pane_map() {
  rex ls --json | jq -r '.sessions[] | [.session_id, .label] | @tsv' | while IFS=$'\t' read -r sid label; do
    rex block ls -s "$sid" --json | jq -r '.blocks[].block_id' | while read -r bid; do
      rex block call -s "$sid" -b "$bid" process 2>/dev/null |
        jq -c --arg s "$sid" --arg w "$label" --arg b "$bid" \
          '([.foreground] + (.ancestors // []))[] | select(. != null) | {pid, session_id: $s, workspace: $w, block_id: $b}'
    done
  done
}

# bridgeSessionId is present only while Remote Control is on.
rc_on() {
  jq -e '.bridgeSessionId // empty' "$HOME/.claude/sessions/$1.json" >/dev/null 2>&1
}

send_line() {
  rex send -s "$1" -b "$2" "$3"
  sleep 1
  rex send-key -s "$1" -b "$2" enter
}
