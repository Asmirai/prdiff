import { describe, expect, test } from "bun:test";
import { categorize, numberPatch, parseDiff, parseExtraRules, unquoteGitPath, type Category } from "../src/diff.ts";

describe("categorize", () => {
  const cases: [string, Category][] = [
    // テスト
    ["src/a.test.ts", "test"], ["src/a.spec.tsx", "test"], ["backend/app/schema_migrations.test.py", "test"],
    ["tests/test_api.py", "test"], ["backend/conftest.py", "test"], ["pkg/foo_test.go", "test"],
    ["spec/models/user_spec.rb", "test"], ["Tests/CoreTests.swift", "test"], ["src/FooTest.java", "test"],
    ["e2e/login.ts", "test"], ["src/__tests__/a.ts", "test"],
    // 自動生成
    ["bun.lock", "generated"], ["backend/uv.lock", "generated"], ["Cargo.lock", "generated"], ["go.sum", "generated"],
    ["package-lock.json", "generated"], ["drizzle/migrations/meta/_journal.json", "generated"],
    // 文書
    ["README.md", "docs"], ["docs/構成.md", "docs"], ["docs/diagram.png", "docs"],
    // 本番（名前に test を含むだけのもの）
    ["backend/app/main.py", "prod"], ["src/latest.ts", "prod"], ["src/contest.py", "prod"],
    ["src/testing_utils.py", "prod"], ["src/Attest.swift", "prod"], ["src/protest/a.ts", "prod"],
  ];
  for (const [path, want] of cases) test(`${path} → ${want}`, () => expect(categorize(path)).toBe(want));
});

describe("unquoteGitPath", () => {
  test("引用符の無いパスはそのまま", () => expect(unquoteGitPath("b/src/a.ts")).toBe("b/src/a.ts"));
  test("8 進数のバイトを UTF-8 の文字に戻す", () =>
    expect(unquoteGitPath('"b/docs/\\346\\247\\213\\346\\210\\220.md"')).toBe("b/docs/構成.md"));
  test("タブと引用符の書き方を戻す", () => expect(unquoteGitPath('"b/a\\tb \\"q\\".txt"')).toBe('b/a\tb "q".txt'));
  test("空白を含むパスの後ろのタブを外す", () => expect(unquoteGitPath("b/my file.txt\t")).toBe("b/my file.txt"));
});

describe("parseDiff", () => {
  const diff = [
    "diff --git a/src/a.ts b/src/a.ts",
    "index 1111111..2222222 100644",
    "--- a/src/a.ts",
    "+++ b/src/a.ts",
    "@@ -1,2 +1,3 @@",
    " keep",
    "-old",
    "+new",
    "+added",
    'diff --git "a/docs/\\346\\247\\213\\346\\210\\220.md" "b/docs/\\346\\247\\213\\346\\210\\220.md"',
    "new file mode 100644",
    "--- /dev/null",
    '+++ "b/docs/\\346\\247\\213\\346\\210\\220.md"',
    "@@ -0,0 +1 @@",
    "+# 構成",
    "diff --git a/gone.test.py b/gone.test.py",
    "deleted file mode 100644",
    "--- a/gone.test.py",
    "+++ /dev/null",
    "@@ -1 +0,0 @@",
    "-x = 1",
    "diff --git a/old name.ts b/new name.ts",
    "similarity index 100%",
    "rename from old name.ts",
    "rename to new name.ts",
    "diff --git a/my logo.png b/my logo.png",
    "Binary files a/my logo.png and b/my logo.png differ",
    "",
  ].join("\n");
  const files = parseDiff(diff);

  test("ファイルごとに分ける", () =>
    expect(files.map((f) => f.path)).toEqual(["src/a.ts", "docs/構成.md", "gone.test.py", "new name.ts", "my logo.png"]));
  test("変更の種類", () => expect(files.map((f) => f.status)).toEqual(["modified", "added", "removed", "renamed", "modified"]));
  test("足した行と消した行を数える（+++ と --- の行は数えない）", () => {
    expect([files[0].additions, files[0].deletions]).toEqual([2, 1]);
    expect([files[2].additions, files[2].deletions]).toEqual([0, 1]);
  });
  test("日本語のパスも種類を付ける", () => expect(files[1].category).toBe("docs"));
  test("消したファイルは変更前のパスで種類を付ける", () => expect(files[2].category).toBe("test"));
});

describe("numberPatch", () => {
  const patch = ["diff --git a/a b/a", "--- a/a", "+++ b/a", "@@ -10,3 +20,3 @@ fn", " keep", "-old", "+new", "\\ No newline at end of file", " tail", ""].join("\n");
  test("変更前と変更後の行番号を付ける", () =>
    expect(numberPatch(patch).map((r) => [r.kind, r.old, r.new])).toEqual([
      ["hunk", null, null], ["ctx", 10, 20], ["del", 11, null], ["add", null, 21], ["ctx", 12, 22],
    ]));
  test("変更のまとまりが無ければ空", () => expect(numberPatch("diff --git a/x b/x\nBinary files differ\n")).toEqual([]));
});

describe("利用者が足す決まり", () => {
  test("既定より先に当てる", () => {
    expect(categorize("src/db/types.ts")).toBe("prod");
    expect(categorize("src/db/types.ts", [{ generated: ["src/db/types.ts"] }])).toBe("generated");
  });
  test("glob で当てる", () => expect(categorize("api/gen/client.ts", [{ generated: ["**/gen/**"] }])).toBe("generated"));
  test("先に並べた決まりを先に当てる", () => {
    const repo = { test: ["fixtures/**"] };
    const global = { generated: ["fixtures/**"] };
    expect(categorize("fixtures/a.json", [repo, global])).toBe("test");
  });
  test("本番に戻すこともできる", () => expect(categorize("tools/test/run.ts", [{ prod: ["tools/**"] }])).toBe("prod"));
  test("設定の形を確かめる", () => {
    expect(parseExtraRules(undefined)).toEqual({});
    expect(parseExtraRules({ generated: ["a"] })).toEqual({ generated: ["a"] });
    expect(() => parseExtraRules({ generate: ["a"] })).toThrow("generate");
    expect(() => parseExtraRules({ test: "a" })).toThrow("配列");
    expect(() => parseExtraRules(["a"])).toThrow();
  });
});
