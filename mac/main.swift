// prdiff を Mac のアプリとして開く。
// アプリの中に入れた server.ts を bun で起動し、その画面を自分の窓に出す。GitHub と Claude Code の認証は、
// ターミナルと同じく gh と claude のものを使う。サーバーがすでに動いていれば（ターミナルの prdiff など）、新しく立てずにそれを開く。
// 自分で立てたサーバーだけ、アプリの終了で止める。
import AppKit
import WebKit

let port = Int(ProcessInfo.processInfo.environment["PRDIFF_PORT"] ?? "") ?? 4477
let home = URL(string: "http://localhost:\(port)/")!
let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/prdiff.log")

/// Finder や Dock から開いたアプリには、ターミナルの PATH が渡らない。bun・gh・claude を見つけるため、
/// ログインのシェルを一度だけ起動して PATH を読む。読めなければ、よく使う場所を並べる。
func loginShellPath() -> String {
  let fallback = ["~/.bun/bin", "~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    .map { NSString(string: $0).expandingTildeInPath }.joined(separator: ":")
  let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
  let p = Process()
  p.executableURL = URL(fileURLWithPath: shell)
  // -i も付ける：bun などのインストーラーは PATH を .zshrc（対話のシェルだけが読む）に書くため
  p.arguments = ["-ilc", "printf '\\n__PRDIFF_PATH__%s' \"$PATH\""]
  let out = Pipe()
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  p.standardInput = FileHandle.nullDevice
  guard (try? p.run()) != nil else { return fallback }
  let deadline = Date().addingTimeInterval(5)
  while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
  if p.isRunning { p.terminate(); return fallback }
  let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  guard let r = text.range(of: "__PRDIFF_PATH__", options: .backwards) else { return fallback }
  let path = text[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
  return path.isEmpty ? fallback : "\(path):\(fallback)"
}

func findExecutable(_ name: String, in path: String) -> String? {
  path.split(separator: ":").map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
  var window: NSWindow!
  var web: WKWebView!
  var server: Process?
  var quitting = false
  var serverReady = false
  var pendingPR: URL?
  var titleObservation: NSKeyValueObservation?

  func applicationDidFinishLaunching(_ note: Notification) {
    buildMenu()
    web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    web.navigationDelegate = self
    web.uiDelegate = self
    web.isInspectable = true
    web.allowsBackForwardNavigationGestures = true

    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860),
                      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = "prdiff"
    window.contentView = web
    window.center()
    window.setFrameAutosaveName("prdiff-main")
    window.makeKeyAndOrderFront(nil)
    // 窓の題を画面の題（開いている PR の題）に合わせる。Dock の窓の一覧やミッションコントロールで見分けられる
    titleObservation = web.observe(\.title, options: [.new]) { [weak self] web, _ in
      let t = web.title ?? ""
      self?.window.title = t.isEmpty ? "prdiff" : t
    }
    showMessage("起動しています…")
    Task { await start() }
  }

  /// PR の URL を渡されたとき（open -a prdiff https://github.com/<owner>/<repo>/pull/<番号>）
  func application(_ app: NSApplication, open urls: [URL]) {
    guard let u = urls.first(where: { $0.host == "github.com" }) else { return }
    if serverReady { openPR(u) } else { pendingPR = u }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

  func applicationWillTerminate(_ note: Notification) {
    quitting = true
    // サーバーは、自分が起動した gh と claude を止めてから終わる。止まらないときは 3 秒で見切る
    guard let p = server, p.isRunning else { return }
    p.terminate()
    let deadline = Date().addingTimeInterval(3)
    while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    if p.isRunning { kill(p.processIdentifier, SIGKILL) }
  }

  // ---- サーバー ----

  func start() async {
    if await ping() { await MainActor.run { ready() }; return }
    let path = await Task.detached { loginShellPath() }.value  // シェルの起動を待つあいだも窓を止めない
    do { try launchServer(path: path) } catch {
      await MainActor.run { showMessage(error.localizedDescription) }
      return
    }
    for _ in 0..<100 {  // 最大 20 秒待つ
      if await ping() { await MainActor.run { ready() }; return }
      if server?.isRunning == false { break }
      try? await Task.sleep(nanoseconds: 200_000_000)
    }
    await MainActor.run { showMessage("サーバーが立ち上がりませんでした。ログ: \(logURL.path)") }
  }

  func launchServer(path: String) throws {
    guard let serverTs = Bundle.main.url(forResource: "server", withExtension: "ts", subdirectory: "app") else {
      throw failure("アプリの中に server.ts がありません。mac/build.sh でビルドし直してください。")
    }
    guard let bun = findExecutable("bun", in: path) else {
      throw failure("bun が見つかりません。https://bun.sh から入れてください。")
    }
    FileManager.default.createFile(atPath: logURL.path, contents: nil)
    let log = try FileHandle(forWritingTo: logURL)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: bun)
    p.arguments = [serverTs.path]
    p.currentDirectoryURL = serverTs.deletingLastPathComponent()
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = path        // server.ts が gh と claude を見つけられるように
    env["PRDIFF_NO_OPEN"] = "1"
    p.environment = env
    p.standardOutput = log
    p.standardError = log
    p.terminationHandler = { [weak self] proc in
      DispatchQueue.main.async {
        guard let self, !self.quitting, self.serverReady else { return }
        self.serverReady = false
        self.showMessage("サーバーが止まりました（終了コード \(proc.terminationStatus)）。ログ: \(logURL.path)\nアプリを開き直すと、もう一度起動します。")
      }
    }
    try p.run()
    server = p
  }

  func failure(_ message: String) -> NSError {
    NSError(domain: "prdiff", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }

  func ping() async -> Bool {
    var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/ping")!)
    req.timeoutInterval = 1
    guard let (data, res) = try? await URLSession.shared.data(for: req),
          (res as? HTTPURLResponse)?.statusCode == 200,
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
    return obj["ok"] as? Bool == true
  }

  // ---- 画面 ----

  func ready() {
    serverReady = true
    if let u = pendingPR { pendingPR = nil; openPR(u) } else { web.load(URLRequest(url: home)) }
  }

  func openPR(_ u: URL) {
    let parts = u.pathComponents  // ["/", owner, repo, "pull", number, ...]
    guard parts.count >= 5, parts[3] == "pull", Int(parts[4]) != nil,
          let target = URL(string: "#/\(parts[1])/\(parts[2])/pull/\(parts[4])", relativeTo: home) else {
      web.load(URLRequest(url: home)); return
    }
    web.load(URLRequest(url: target))
  }

  func showMessage(_ text: String) {
    let escaped = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
    web.loadHTMLString("""
      <body style="margin:0;height:100vh;display:grid;place-items:center;background:#0d1117;color:#9198a1;
        font:14px -apple-system,sans-serif;white-space:pre-wrap;text-align:center">\(escaped)</body>
      """, baseURL: nil)
  }

  /// 窓の中で開くのは prdiff のページ（と、知らせを出すための about:blank）だけ。
  /// ほかの http・https のリンク（GitHub で開く など）は、ふだんのブラウザに渡す。それ以外（file: など）は開かない
  func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let u = action.request.url else { decisionHandler(.cancel); return }
    if isPrdiffPage(u) || u.absoluteString == "about:blank" { decisionHandler(.allow); return }
    openOutside(u)
    decisionHandler(.cancel)
  }

  /// target="_blank" のリンク
  func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
    if let u = action.request.url { openOutside(u) }
    return nil
  }

  func isPrdiffPage(_ u: URL) -> Bool {
    u.scheme == "http" && ["localhost", "127.0.0.1"].contains(u.host ?? "") && u.port == port
  }

  func openOutside(_ u: URL) {
    if ["http", "https"].contains(u.scheme ?? "") { NSWorkspace.shared.open(u) }
  }

  // ---- メニュー（コピー・貼り付けなどのキーは、メニューに無いと効かない） ----

  func buildMenu() {
    let main = NSMenu()
    func menu(_ title: String, _ items: [NSMenuItem]) {
      let top = NSMenuItem()
      let m = NSMenu(title: title)
      items.forEach(m.addItem)
      top.submenu = m
      main.addItem(top)
    }
    func item(_ title: String, _ action: Selector, _ key: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
      let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
      i.keyEquivalentModifierMask = mods
      return i
    }
    menu("prdiff", [item("prdiff を隠す", #selector(NSApplication.hide(_:)), "h"), .separator(),
                    item("prdiff を終了", #selector(NSApplication.terminate(_:)), "q")])
    menu("編集", [item("取り消す", Selector(("undo:")), "z"), item("やり直す", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                 item("カット", #selector(NSText.cut(_:)), "x"), item("コピー", #selector(NSText.copy(_:)), "c"),
                 item("ペースト", #selector(NSText.paste(_:)), "v"), item("すべてを選択", #selector(NSText.selectAll(_:)), "a")])
    menu("表示", [item("更新", #selector(refresh), "r"), item("PR の一覧へ", #selector(goHome), "l", [.command, .shift]),
                 item("戻る", #selector(goBack), "["), item("進む", #selector(goForward), "]")])
    menu("ウインドウ", [item("しまう", #selector(NSWindow.performMiniaturize(_:)), "m"),
                     item("閉じる", #selector(NSWindow.performClose(_:)), "w")])
    NSApp.mainMenu = main
  }

  /// 画面を作り直さず、prdiff の「更新」と同じく GitHub から読み直す（開いている解説や質問は残る）
  @objc func refresh() {
    web.evaluateJavaScript("window.prdiffRefresh ? (window.prdiffRefresh(), true) : false") { result, _ in
      if (result as? Bool) != true { self.web.reload() }
    }
  }
  @objc func goHome() { if serverReady { web.load(URLRequest(url: home)) } }
  @objc func goBack() { web.goBack() }
  @objc func goForward() { web.goForward() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
