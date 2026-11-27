# prdiff

GitHub の PR の差分を、手元のブラウザで読むための個人用ツール。GitHub の「Files changed」に、次の 3 つを足す。

- **最初は本番コードだけを出す。** テスト・文書・自動生成のファイルは、ボタンを押すまで隠す。
- **ファイルごとの解説。** 「解説」を押すと、Claude Code が差分の行ごとに説明を書き、その行の真下に差し込む。
- **質問欄。** PR について続けて質問できる。手元に clone があれば、Claude Code が差分の外のコードも読んで答える。

サーバーは自分のマシンの `127.0.0.1` でだけ動く。ログイン画面もデータベースも無い。

## 要るもの

- macOS（ブラウザを `open` で開く）
- [Bun](https://bun.sh)
- [GitHub CLI](https://cli.github.com)（`gh auth login` 済み）
- [Claude Code](https://docs.claude.com/en/docs/claude-code)（claude.ai でログイン済み）

GitHub と Claude の認証は、`gh` と `claude` のものをそのまま使う。prdiff はトークンを持たない。

## 入れ方

```sh
git clone https://github.com/Asmirai/prdiff.git
cd prdiff
bun install
ln -s "$PWD/server.ts" ~/.local/bin/prdiff   # PATH の通ったフォルダならどこでもよい
```

## 使い方

```sh
prdiff                                          # 自分の PR の一覧を開く
prdiff https://github.com/<owner>/<repo>/pull/<番号>   # その PR を開く
```

サーバーがすでに動いていれば、新しく立てずにブラウザを開くだけにする。

| 環境変数 | 既定 | 意味 |
| --- | --- | --- |
| `PRDIFF_PORT` | `4477` | 待ち受けるポート |
| `PRDIFF_NO_OPEN` | なし | 値があれば、起動してもブラウザを開かない |
| `PRDIFF_REPO_DIRS` | なし | 手元の clone を探すフォルダを `:` 区切りで足す。ほかに `~/Desktop/<repo>`、`~/src/<repo>`、`~/<repo>` を探す |

テスト・文書・自動生成のファイルは、パスで見分ける。見分け方は `server.ts` の先頭の `CATEGORY_RULES` にある。自動生成のファイルは、使うプロジェクトに合わせて書き換える。

作った解説とやりとりは `~/.cache/prdiff/` に残る。

## 守り

ブラウザで開いた別のサイトが prdiff を呼べると、そのサイトは `gh` の権限で private リポジトリを読める。Claude Code も動かせる。それを防ぐため、prdiff は次のことをする。

- `127.0.0.1` でだけ待ち受け、`Host` ヘッダーが `localhost:<PORT>` か `127.0.0.1:<PORT>` でない要求を断る。
- Claude Code を動かす要求と手元に書く要求は、POST・自分の `Origin`・`content-type: application/json` がそろわなければ断る。
- 解説では Claude Code に道具を渡さない。質問では読むだけの道具（Read・Grep・Glob）を渡し、`.env` や鍵のファイルは読ませない。
- `gh` と `claude` は、シェルを通さずに引数の配列で呼ぶ。
- 画面は、PR のタイトル・本文・差分・AI の答えを HTML として解釈しない。
