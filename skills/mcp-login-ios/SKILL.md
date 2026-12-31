---
name: mcp-login-ios
description: iOS の Rex で操作しているユーザーのために、Claude Code の MCP サーバーの OAuth ログインを iPhone / iPad のブラウザで完了させる。「iPhone から MCP にログインしたい」「出先で MCP の認証が切れた」と言われたときや、iOS の Rex がつながっている状態で MCP サーバーが Needs authentication のときに使う。
---

# mcp-login-ios

承認後の戻り先 `http://localhost:<port>/callback` は iOS 端末自身を指し、この Mac には届かない。
ページが開けなかった URL をユーザーから受け取り、待ち受け中の `claude mcp login` に渡して完了させる。

引数はサーバー名(複数可)。省略時は `claude mcp list` が `Needs authentication` と表示するサーバー。
複数ある場合は 1 つずつ行う。

## 手順

1. `rex client ls` で iOS 端末の ID を確認する。なければ、ユーザーに iOS の Rex の接続と
   Settings > General の Remote Control をオンにするよう頼む。

2. ペインを作ってログインを起動する。

   ```bash
   rex split -b "$REX_BLOCK" --split=right --json -- zsh -ic "claude mcp login --no-browser <server>; echo FINISHED; exec zsh"
   ```

   出力の `block_ids` が作ったペイン。

3. 認可 URL を取り出して iOS 端末で開く。

   ```bash
   url=$(rex capture -b <pane> --trim | awk '/^ *https:\/\//{f=1} /Waiting/{f=0} f' | tr -d ' \n')
   rex -C <client> do client.url.open url="$url"
   ```

4. ユーザーに次を伝えて、返答を待つ。ログインのプロセスはペインで待ち続ける。
   - 承認すると「サーバに接続できなかったため、ページを開けません」と表示されるが、想定どおり。
   - その画面のアドレスバーの URL をすべてコピーして、このチャットに貼る。

5. 受け取った URL が `http://localhost:` か `http://127.0.0.1:` で始まり、`code=` を含むことを
   確認して、ペインに送る。

   ```bash
   rex send -b <pane> '<URL>' && rex send-key -b <pane> Enter
   ```

6. `rex capture -b <pane> --trim` で `Authenticated with` を確認し、`claude mcp list` が
   `Connected` になったことを確かめてから、`rex block close <pane>` でペインを閉じる。

7. 実行中のセッションでツールを使うには `/mcp` で再接続するよう、ユーザーに伝える。
