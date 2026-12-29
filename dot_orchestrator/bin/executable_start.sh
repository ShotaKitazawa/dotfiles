#!/usr/bin/env bash
# Usage: start.sh REPO_DIR TASK [--no-worktree]
# Opens a tab in the repository's workspace and starts Claude Code with Remote Control.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

repo_dir=${1:?usage: start.sh REPO_DIR TASK [--no-worktree]}
task=${2:?usage: start.sh REPO_DIR TASK [--no-worktree]}
mode=${3:-}

cd "$repo_dir"
dir=$PWD
if common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
  main=$(dirname "$common")
  repo=$(basename "$main")
  if [ "$mode" != --no-worktree ]; then
    worktree_of() {
      git -C "$main" worktree list --porcelain |
        awk -v ref="branch refs/heads/$task" '/^worktree /{p=substr($0,10)} $0==ref{print p}'
    }
    dir=$(worktree_of)
    if [ -z "$dir" ]; then
      cd "$main"
      if git show-ref --verify --quiet "refs/heads/$task"; then gwq add "$task" >&2; else gwq add -b "$task" >&2; fi
      dir=$(worktree_of)
    fi
    [ -n "$dir" ] || die "worktree for $task was not created"
  fi
else
  repo=$(basename "$dir")
fi

sid=$(session_id_by_label "$repo")
if [ -z "$sid" ]; then
  created=$(rex new "$repo" -c "$dir" --window "$task" --json)
  sid=$(jq -r .session_id <<<"$created")
  bid=$(jq -r '.initial_windows[0].block_ids[0]' <<<"$created")
else
  bid=$(rex window new "$task" -s "$sid" -c "$dir" --focus=false --json | jq -r '.block_ids[0]')
fi

name="$repo/$task"
sleep 2
send_line "$sid" "$bid" "$(printf 'cd %q && claude -n %q --remote-control %q' "$dir" "$name" "$name")"

jq -nc --arg name "$name" --arg dir "$dir" --arg s "$sid" --arg b "$bid" \
  '{name: $name, dir: $dir, session_id: $s, block_id: $b}'
