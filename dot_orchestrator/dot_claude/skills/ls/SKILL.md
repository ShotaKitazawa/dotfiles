---
name: ls
description: Claude Code session の一覧と、それぞれが何をしているかを返す。引数があれば該当するものに絞る。
---

`~/.orchestrator/bin/sessions.sh` を実行する。読み取り専用で、どの session にも何も送らない。
`last_user` と `last_assistant` で足りないものだけ `log` の末尾を読む。

自分自身 (orchestrator) を除き、workspace ごとに 1 session 1 行で返す。

`<session 名> | 状態 | RC あり/なし | 何をしているか`

引数: $ARGUMENTS
