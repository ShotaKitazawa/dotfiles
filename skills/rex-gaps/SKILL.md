---
name: rex-gaps
description: Rex の機能ギャップ一覧(private gist)を棚卸しする。Rex の changelog を前回検査以降について確認し、対応された項目を Resolved へ移動して gist を更新する。引数 `add <text>` で項目を追記。「rex がアップデートされた」「rex で対応されたか確認して」と言われたときや、Rex の足りない機能の管理はこの skill 経由で行う。
---

# rex-gaps

Rex に足りない機能の一覧を管理する。データは private gist、この skill は棚卸し手順のみ。

- Gist ID: `b5c3286f21e82a170552fa908ea9c314`(ファイル名 `rex-gaps.md`)
- gist の構成: `## 検査状況` / `## Gaps` / `## Resolved` / `## 検査履歴`。一覧には機能ギャップと解決の確認方法だけを書き、作業 TODO は書かない
- gh コマンドは `GH_HOST=github.com` を明示する

## 手順(引数なし = 棚卸し)

1. 一覧を取得する:
   ```sh
   GH_HOST=github.com gh api gists/b5c3286f21e82a170552fa908ea9c314 --jq '.files["rex-gaps.md"].content'
   ```
2. https://www.superlogical.com/rex/changelog を取得し、`## 検査状況` の日付より新しいエントリを**すべて読む**(表現が項目名と一致しないことがあるので、キーワード検索だけで判定しない)。新しいエントリがなければ、そう報告して終了する(`force` 指定時は全エントリを確認)
3. 対応していそうなエントリがあれば、項目の「解決の確認方法」を手元で実施する。`rex version` と `rex server status` でローカルのバージョンも確認する
4. 分類する:
   - **未対応**: 一覧に残す
   - **対応済み・要更新**: 対応したバージョンがローカルより新しい(preview のみの場合もここ)。一覧に残して注記する
   - **解決済み**: ローカルで確認できた。`- [x]` にして `## Resolved` へ移動する
5. 検査状況の日付を changelog の最新エントリの日付に更新し、検査履歴に 1 行追記して gist を更新する:
   ```sh
   jq -n --rawfile c <更新後ファイル> '{files: {"rex-gaps.md": {content: $c}}}' \
     | GH_HOST=github.com gh api -X PATCH gists/b5c3286f21e82a170552fa908ea9c314 --input - > /dev/null
   ```
6. 未対応・要更新・解決済みの件数と、項目に関係しそうな新機能を報告する

## 手順(`add <text>`)

`## Gaps` の末尾に `- [ ] <text>` と解決の確認方法を追記し、手順 5 の方法で更新する(検査状況・検査履歴は変えない)。
