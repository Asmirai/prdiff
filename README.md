# prdiff

GitHub の PR の差分を、手元の Mac で読むためのツール。GitHub の「Files changed」に、次のものを足す。

- **最初は本番コードだけを出す。** テスト・文書・自動生成のファイルは、ボタンを押すまで隠す。
- **ファイルごとの解説。** 「解説」を押すと、Claude Code が差分の行ごとに説明を書き、その行の真下に差し込む。
- **質問欄。** PR について続けて質問できる。手元に clone があれば、Claude Code が差分の外のコードも読んで答える。
- **リポジトリごとの一覧。** 自分の PR を、リポジトリごとに分けて並べる。左の一覧でリポジトリを選ぶと、そのリポジトリの PR だけを出す。

![prdiff で PR を開いた画面。差分の上に、Claude Code が書いたファイルの概要と、行ごとの解説が出ている](docs/screenshot.png)

Mac のアプリとしても、ブラウザでも使える。どちらも、サーバーは自分の Mac の `127.0.0.1` でだけ動く。ログイン画面もデータベースも無い。

## 要るもの

- macOS 14 以降
- [Bun](https://bun.sh)
- [GitHub CLI](https://cli.github.com)（`gh auth login` 済み）
- [Claude Code](https://docs.claude.com/en/docs/claude-code)（ログイン済み）

GitHub と Claude の認証は、`gh` と `claude` のものをそのまま使う。prdiff はトークンを持たない。

## 入れ方

```sh
git clone https://github.com/Asmirai/prdiff.git
cd prdiff
bun install
```

続けて、使い方に合わせてどちらか、または両方を入れる。

```sh
./mac/build.sh install                       # Mac のアプリ。/Applications/prdiff.app を作る
ln -s "$PWD/server.ts" ~/.local/bin/prdiff   # ターミナルの prdiff コマンド。PATH の通ったフォルダならどこでもよい
```

アプリには、サーバーと画面と依存のパッケージを入れる。そのため、入れた後は clone を動かしても消してもよい。アプリを外すときは `./mac/build.sh uninstall` を実行する。

## 使い方

### アプリ

prdiff.app を開くと、サーバーを起動して自分の窓に PR の一覧を出す。アプリを終了すると、アプリが起動したサーバーも止まる。ターミナルの prdiff でサーバーがすでに動いていれば、新しく立てずにそれを開く。

PR を直接開くときは、URL を渡す。

```sh
open -a prdiff https://github.com/<owner>/<repo>/pull/<番号>
```

| キー | すること |
| --- | --- |
| ⌘R | GitHub から読み直す |
| ⇧⌘L | PR の一覧に戻る |
| ⌘[ ・ ⌘] | 戻る・進む |
| ⌘I | 質問欄を開く（PR の画面） |

「GitHub で開く」などの外へのリンクは、ふだんのブラウザで開く。サーバーのログは `~/Library/Logs/prdiff.log` に出る。

アプリが `~/Desktop` や `~/Documents` の下のファイルを読むとき、macOS はそのフォルダを読む許可を求める。質問に答えるために、そこにある clone を読むときなどが当たる。許可するかどうかを答えるまで、アプリの処理は止まる。アプリはその場かぎりの署名なので、ビルドし直すと macOS は別のアプリとみなし、もう一度許可を求める。

### ターミナル

```sh
prdiff                                                # 自分の PR の一覧をブラウザで開く
prdiff https://github.com/<owner>/<repo>/pull/<番号>   # その PR を開く
```

サーバーがすでに動いていれば、新しく立てずにブラウザを開くだけにする。

| 環境変数 | 既定 | 意味 |
| --- | --- | --- |
| `PRDIFF_PORT` | `4477` | 待ち受けるポート |
| `PRDIFF_NO_OPEN` | なし | 値があれば、起動してもブラウザを開かない |
| `PRDIFF_REPO_DIRS` | なし | 手元の clone を探すフォルダを `:` 区切りで足す。ほかに `~/Desktop/<repo>`、`~/src/<repo>`、`~/<repo>` を探す |

### 読み直す

一覧と PR は、一度読むと画面が覚えておく。GitHub から読み直すときは、右上の「更新」を押すか、一番上からトラックパッドでさらに上へ引っ張る。アプリでは ⌘R でも読み直せる。

作った解説と質問のやりとりは `~/.cache/prdiff/` に残る。解説は PR の最新のコミットごとに残す。新しいコミットを push した後は、解説を作り直す。

## ファイルの分け方

テスト・文書・自動生成のファイルは、パスで見分ける。既定の決まりは `src/diff.ts` の `CATEGORY_RULES` にあり、上から順に当てて最初に合ったものを使う。

| 種類 | 例 |
| --- | --- |
| 自動生成 | `bun.lock`・`uv.lock`・`Cargo.lock` などのロックファイル、`package-lock.json`、`go.sum`、Drizzle の `migrations/meta/*.json` |
| 文書 | `.md`・`.mdx` のファイル、`docs/` の下 |
| テスト | `foo.test.ts`・`foo.test.py` のように `.test.` か `.spec.` を含む名前、`test_foo.py`、`foo_test.go`、`conftest.py`、`FooTests.swift`、`tests/`・`spec/`・`e2e/`・`__tests__/` の下 |
| 本番コード | 上のどれにも当たらないもの |

データベースのスキーマから作る型のように、プロジェクトに固有のファイルは、`~/.config/prdiff/config.json` で足す。種類ごとに glob を並べる。

```json
{
  "extraRules": { "generated": ["**/*.generated.ts"] },
  "repos": {
    "<owner>/<repo>": { "extraRules": { "generated": ["src/db/types.ts"], "test": ["fixtures/**"] } }
  }
}
```

`repos` に書いた決まりはそのリポジトリの PR にだけ当て、`extraRules` は全部の PR に当てる。当てる順は、リポジトリの決まり、全体の決まり、既定の決まり。種類は `generated`（自動生成）・`docs`（文書）・`test`（テスト）・`prod`（本番コード）。設定は PR を読むたびに読むので、書き換えた後に開き直す必要は無い。

## 開発

```sh
bun server.ts          # ブラウザ版を動かす
bun test               # 差分の読み取りとファイルの分け方のテスト
bun run typecheck      # 型の検査
./mac/build.sh build   # アプリを mac/build/prdiff.app に作る（/Applications には入れない）
```

アプリは、入れたときの server.ts と index.html で動く。直したときは `./mac/build.sh install` で入れ直す。

## 守り

ブラウザで開いた別のサイトが prdiff を呼べると、そのサイトは `gh` の権限で private リポジトリを読める。Claude Code も動かせる。それを防ぐため、prdiff は次のことをする。

- `127.0.0.1` でだけ待ち受け、`Host` ヘッダーが `localhost:<PORT>` か `127.0.0.1:<PORT>` でない要求を断る。
- Claude Code を動かす要求と手元に書く要求は、POST・自分の `Origin`・`content-type: application/json` がそろわなければ断る。
- 解説では Claude Code に道具を渡さない。質問では読むだけの道具（Read・Grep・Glob）を渡し、`.env` や鍵のファイルは読ませない。
- `gh` と `claude` は、シェルを通さずに引数の配列で呼ぶ。
- 画面は、PR のタイトル・本文・差分・AI の答えを HTML として解釈しない。
- アプリの窓は prdiff のページだけを開く。ほかの http・https の URL はふだんのブラウザに渡し、`file:` などの URL は開かない。
- サーバーは止まるとき、自分が起動した `gh` と `claude` も止める。アプリを終了した後に、作成中の解説の `claude` が残らない。
