// PR の差分（gh pr diff の出力）を、ファイルごとに分けて種類を付ける。サーバーから切り離してテストできるようにしてある。

// ---- ファイルの種類の判定（上から順に当て、最初に合ったもの） ----
// どのプロジェクトにも当てはまる決まりだけを置く。プロジェクトに固有のファイルは、設定ファイルの extraRules で足す。
export type Category = "generated" | "docs" | "test" | "prod";
export const CATEGORIES: Category[] = ["generated", "docs", "test", "prod"];
export const CATEGORY_RULES: { category: Category; test: (p: string) => boolean }[] = [
  {
    category: "generated",
    test: (p) =>
      /(^|\/)migrations\/meta\/[^/]+\.json$/.test(p) ||   // Drizzle が書くマイグレーションの記録
      // ロックファイル（bun.lock・uv.lock・poetry.lock・Cargo.lock・Gemfile.lock など）
      /(^|\/)[^/]+\.lockb?$/.test(p) ||
      /(^|\/)(package-lock\.json|pnpm-lock\.yaml|go\.sum)$/.test(p),
  },
  { category: "docs", test: (p) => /\.(md|mdx)$/.test(p) || p.startsWith("docs/") },
  {
    category: "test",
    test: (p) =>
      /\.(test|spec)\.[^/.]+$/.test(p) ||                // foo.test.ts・foo.test.py・foo.spec.rb など、言語を問わない
      /(^|\/)test_[^/]+\.py$/.test(p) ||                // pytest の test_foo.py
      /_(test|spec)\.[^/.]+$/.test(p) ||                 // foo_test.go・foo_test.py・foo_spec.rb
      /(^|\/)conftest\.py$/.test(p) ||                  // pytest の共通の準備
      /[a-z0-9]Tests?\.(swift|kt|java|cs)$/.test(p) ||     // XCTest の FooTests.swift・JUnit の FooTest.java
      /(^|\/)(e2e|__tests__|tests?|spec)\//i.test(p),      // Swift の Tests/ のように大文字で始まるフォルダも
  },
];
/** 利用者が足す決まり。種類ごとに glob（例："src/db/types.ts"、"**\/*.generated.ts"）を並べる。既定の決まりより先に当てる。 */
export type ExtraRules = Partial<Record<Category, string[]>>;

/** extra は先に当てる順に並べる（例：リポジトリごとの決まり、全体の決まり）。 */
export function categorize(path: string, extra: ExtraRules[] = []): Category {
  for (const layer of extra)
    for (const c of CATEGORIES) for (const pattern of layer[c] ?? []) if (new Bun.Glob(pattern).match(path)) return c;
  for (const r of CATEGORY_RULES) if (r.test(path)) return r.category;
  return "prod";
}

/** 設定ファイルの extraRules を確かめて取り出す。形が違えば、どこが違うかを言って投げる。 */
export function parseExtraRules(value: unknown): ExtraRules {
  if (value === undefined) return {};
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new Error("extraRules は、種類ごとに glob の配列を持つオブジェクトにしてください");
  const out: ExtraRules = {};
  for (const [k, v] of Object.entries(value)) {
    if (!CATEGORIES.includes(k as Category)) throw new Error(`extraRules の種類 ${k} はありません（${CATEGORIES.join("・")} のどれか）`);
    if (!Array.isArray(v) || !v.every((x) => typeof x === "string")) throw new Error(`extraRules.${k} は文字列の配列にしてください`);
    out[k as Category] = v;
  }
  return out;
}

export type FileDiff = { path: string; status: string; additions: number; deletions: number; category: Category; patch: string };

// git は日本語や空白を含むパスを "b/docs/\\346\\247..." のように、引用符と 8 進数のバイトで書く。元の文字に戻す。
export function unquoteGitPath(raw: string): string {
  const t = raw.replace(/\t$/, "");
  if (!(t.startsWith('"') && t.endsWith('"'))) return t;
  const bytes: number[] = [];
  const ESC: Record<string, number> = { n: 10, t: 9, r: 13, '"': 34, "\\": 92, a: 7, b: 8, f: 12, v: 11 };
  const inner = t.slice(1, -1);
  for (let i = 0; i < inner.length; i++) {
    const c = inner[i];
    if (c !== "\\") { bytes.push(...new TextEncoder().encode(c)); continue; }
    const o = inner.slice(i + 1, i + 4);
    if (/^[0-7]{3}$/.test(o)) { bytes.push(parseInt(o, 8)); i += 3; }
    else { bytes.push(ESC[inner[i + 1]] ?? inner.charCodeAt(i + 1)); i += 1; }
  }
  return new TextDecoder().decode(new Uint8Array(bytes));
}
const stripPrefix = (p: string, pre: string) => (p.startsWith(pre) ? p.slice(pre.length) : p);

export function parseDiff(diff: string, extra: ExtraRules[] = []): FileDiff[] {
  const chunks = diff.split(/^(?=diff --git )/m).filter((c) => c.startsWith("diff --git "));
  return chunks.map((patch) => {
    const hunkAt = patch.search(/^@@/m);
    const header = hunkAt >= 0 ? patch.slice(0, hunkAt) : patch;
    const body = hunkAt >= 0 ? patch.slice(hunkAt) : "";
    let path = "?";
    let m: RegExpMatchArray | null;
    if ((m = header.match(/^\+\+\+ (.+)$/m)) && m[1] !== "/dev/null") path = stripPrefix(unquoteGitPath(m[1]), "b/");
    else if ((m = header.match(/^rename to (.+)$/m))) path = unquoteGitPath(m[1]);
    else if ((m = header.match(/^--- (.+)$/m)) && m[1] !== "/dev/null") path = stripPrefix(unquoteGitPath(m[1]), "a/");
    // バイナリのファイルやモードだけの変更は ---・+++ の行が無いので、先頭の行から読む
    else if ((m = header.match(/^diff --git (?:"(?:[^"\\]|\\.)*"|a\/.+?) ("(?:[^"\\]|\\.)*"|b\/.+)$/m))) path = stripPrefix(unquoteGitPath(m[1]), "b/");
    const status = /^new file mode/m.test(header) ? "added"
      : /^deleted file mode/m.test(header) ? "removed"
      : /^rename from /m.test(header) ? "renamed" : "modified";
    let additions = 0, deletions = 0;
    for (const line of body.split("\n")) {
      if (line.startsWith("+")) additions++;
      else if (line.startsWith("-")) deletions++;
    }
    return { path, status, additions, deletions, category: categorize(path, extra), patch };
  });
}

// 差分の行に、変更前と変更後の行番号を付ける。解説の範囲（from・to）はこの並びの番号で指す。
export type Row = { kind: "hunk" | "add" | "del" | "ctx"; text: string; old: number | null; new: number | null };
export function numberPatch(patch: string): Row[] {
  const at = patch.indexOf("\n@@");
  if (at < 0) return [];
  const lines = patch.slice(at + 1).split("\n");
  while (lines.length && lines[lines.length - 1] === "") lines.pop();
  const rows: Row[] = [];
  let o = 0, n = 0;
  for (const line of lines) {
    const h = line.match(/^@@ -(\d+)(?:,\d+)? \+(\d+)/);
    if (h) { o = +h[1]; n = +h[2]; rows.push({ kind: "hunk", text: line, old: null, new: null }); }
    else if (line.startsWith("\\")) continue;
    else if (line.startsWith("+")) rows.push({ kind: "add", text: line, old: null, new: n++ });
    else if (line.startsWith("-")) rows.push({ kind: "del", text: line, old: o++, new: null });
    else rows.push({ kind: "ctx", text: line, old: o++, new: n++ });
  }
  return rows;
}
