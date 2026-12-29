---
name: go
description: 言葉で指定された作業の session を Claude Duet から使える状態にして、その名前を返す。
---

対象: $ARGUMENTS

`~/.orchestrator/bin/sessions.sh` の結果と対象を照らし合わせて、次のどれかにする。

- 新規作成する: 「新規」と指定された、または当たる session が無い。
- 既存を使う: 対象が session 名や作業内容から、作業中の session 1 つに明らかに結びつく。
- それ以外は番号で選んでもらう。リポジトリ名だけの指定や、「既存」だけで 1 つに絞れない場合が
  これに当たる。候補が 1 つでも聞き、候補は省かず全部並べて、番号付きリストの最後の項目を必ず
  「新しく作る」にする。

既存を使う場合、`remote_control` が false なら、画面に書きかけが無いことを確かめて
`enable-rc.sh PID` を実行する。

新規作成は `start.sh` で行う。リポジトリが特定できなければ聞く。作業内容が指定されて
いなければ、TASK は聞かずに `remote-<MMDD-HHMM>` にする。起動後に `sessions.sh` で
`remote_control` が true になったことを確かめ、ならなければ `rex capture` で画面を見て報告する。

最後に、Duet に伝える session 名を 1 行で返す。
