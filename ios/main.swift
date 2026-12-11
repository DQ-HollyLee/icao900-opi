//
//  ICAO 900 · OPI — iOS / iPadOS 壳（对应 Android 的 MainActivity + TurnController
//  + ChatClient + AiClient 四个类，合并为一个文件）。
//
//  结构：WKWebView 加载 app://local/（自定义 scheme，WKURLSchemeHandler 读
//  Bundle 内的 assets/ 与 Documents/rec/ 里的录音），网页与原生之间用
//  window.webkit.messageHandlers 代替 Android 的 addJavascriptInterface。
//  录音：AVAudioEngine 采集 16k/单声道/Int16 + 与 Android 相同的
//  静音检测 / 自动停止 / 响度归一 / WAV 写盘。
//  识别：SFSpeechRecognizer（en-US），与录音共用同一条音频引擎。
//  网络：ICAOChat（OpenAI 兼容 /chat/completions）与 AI 转写
//  （/audio/transcriptions，multipart）用 URLSession 移植。
//  本地 llama 模型（Android 的 ICAOAsr）在 iOS 上不提供：前端会自动
//  降级到"系统识别 / AI 云端转写"。
//
//  编译：ios/build_ios.sh（macOS + Xcode 命令行工具）
//

import UIKit
import WebKit
import AVFoundation
import Speech

// MARK: - 入口

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv,
                 nil, NSStringFromClass(AppDelegate.self))

// MARK: - AppDelegate

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = ViewController()
        window?.makeKeyAndVisible()
        return true
    }
}

// MARK: - ViewController（承载 WebView + 桥路由）

final class ViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate {
    var webView: WKWebView!
    var turn: TurnEngine!
    var chatClient: ChatClient!
    var recPlayer: RecPlayer!
    private var schemeHandler: AssetSchemeHandler!

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersHomeIndicatorAutoHidden: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.043, green: 0.122, blue: 0.227, alpha: 1)  // #0B1F3A

        let cfg = WKWebViewConfiguration()
        schemeHandler = AssetSchemeHandler()
        cfg.setURLSchemeHandler(schemeHandler, forURLScheme: "app")
        cfg.mediaTypesRequiringUserActionForPlayback = []          // 考官提问要能自动播
        let ucc = WKUserContentController()
        ucc.add(self, name: "icao")
        ucc.addUserScript(WKUserScript(source: ViewController.bridgeScript(),
                                        injectionTime: .atDocumentStart,
                                        forMainFrameOnly: true))
        cfg.userContentController = ucc

        webView = WKWebView(frame: view.bounds, configuration: cfg)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.navigationDelegate = self
        webView.scrollView.bounces = false
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.957, green: 0.973, blue: 0.992, alpha: 1)  // #F4F8FD
        view.addSubview(webView)

        turn = TurnEngine(self)
        chatClient = ChatClient(self)
        recPlayer = RecPlayer(self)

        // 只允许 app:// 内部导航
        webView.load(URLRequest(url: URL(string: "app://local/index.html")!))

        // 麦克风 + 语音识别授权（与 Android onCreate 里请求权限对应）
        requestPermissions()

        // 切后台 / 来电：中断录音并通知前端（对应 Android onPause 的 hardStop）
        NotificationCenter.default.addObserver(
            self, selector: #selector(onResignActive),
            name: UIApplication.willResignActiveNotification, object: nil)
    }

    @objc private func onResignActive() {
        turn.hardStop()
        Diag.shared.flush()          // 切后台前把没刷盘的日志落下去
    }

    private func requestPermissions() {
        let sess = AVAudioSession.sharedInstance()
        sess.requestRecordPermission { [weak self] ok in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.js("Host.onPermission&&Host.onPermission(\(ok))")
                if !ok {
                    self.js("Host.onError&&Host.onError('没有麦克风权限，录音评分不可用')")
                }
            }
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] st in
            DispatchQueue.main.async {
                let ok = st == .authorized
                self?.js("window.__asrOK=\(ok)")
            }
        }
    }

    // MARK: 桥脚本（在 document.start 注入，等价 Android 的三个 addJavascriptInterface）

    static func bridgeScript() -> String {
        let ver = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
        let dev = "\(UIDevice.current.name) / iOS \(UIDevice.current.systemVersion)"
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return """
        (function () {
          if (window.__icaoBridgeInstalled) return; window.__icaoBridgeInstalled = true;
          function nb(m, a) { try { window.webkit.messageHandlers.icao.postMessage({ m: m, a: a || [] }); } catch (e) {} }
          window.__devInfo = '\(dev)';
          window.__asrOK = false;
          window.__chatBusy = false;
          window.ICAOMeta = {
            version: function () { return '\(ver)'; },
            platform: function () { return 'ios'; }
          };
          window.ICAOBridge = {
            ready: function () { nb('ready'); },
            deviceInfo: function () { return window.__devInfo; },
            asrAvailable: function () { return window.__asrOK === true; },
            setAsrEnabled: function (v) { nb('setAsrEnabled', [v]); },
            setAi: function (e, b, m, k) { nb('setAi', [e, b, m, k]); },
            setPreferOnline: function (v) { nb('setPreferOnline', [v]); },
            setClip: function (n) { nb('setClip', [n]); },
            setAutoStop: function (v) { nb('setAutoStop', [v]); },
            pruneExamAudio: function (ids) { nb('pruneExamAudio', [ids]); },
            pruneChatAudio: function (ids) { nb('pruneChatAudio', [ids]); },
            startTurn: function (ms) { nb('startTurn', [ms]); },
            stopTurn: function () { nb('stopTurn'); },
            recB64: function (n) { nb('recB64', [n]); },
            playRec: function (n) { nb('playRec', [n]); },
            stopRec: function () { nb('stopRec'); },
            cancelTurn: function () { nb('cancelTurn'); },
            aiTranscribe: function (u) { nb('aiTranscribe', [u]); },
            setDebug: function (v) { nb('setDebug', [v]); },
            debugInfo: function () { nb('debugInfo'); },
            exportLog: function () { nb('exportLog'); },
            log: function (tag, msg) { nb('log', [tag, msg]); }
          };
          window.ICAOChat = {
            isBusy: function () { return window.__chatBusy === true; },
            chat: function (mj, b, m, k, t, tag) { nb('chat', [mj, b, m, k, t, tag]); }
          };
        })();
        """
    }

    // MARK: WKScriptMessageHandler —— 把 JS 调用路由到引擎

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let m = body["m"] as? String,
              let a = body["a"] as? [Any] else { return }

        func str(_ i: Int) -> String { i < a.count ? (a[i] as? String ?? "") : "" }
        func bool(_ i: Int) -> Bool {
            if i >= a.count { return false }
            if let v = a[i] as? Bool { return v }
            if let v = a[i] as? NSNumber { return v.boolValue }
            return false
        }
        func dbl(_ i: Int) -> Double {
            if i >= a.count { return 0 }
            if let v = a[i] as? NSNumber { return v.doubleValue }
            return 0
        }

        logBridge(m, a)

        switch m {
        case "ready":           js("Host.onReady&&Host.onReady()")
        case "setAsrEnabled":   turn.asrEnabled = bool(0)
        case "setAi":           turn.setAi(bool(0), str(1), str(2), str(3))
        case "setPreferOnline": turn.preferOnline = bool(0)
        case "setClip":         turn.setClip(str(0))
        case "setAutoStop":     turn.autoStop = bool(0)
        case "pruneExamAudio":  turn.prune("exam_", keep: str(0), idParts: 2)
        case "pruneChatAudio":  turn.prune("opic_", keep: str(0), idParts: 1)
        case "startTurn":       turn.start(Int(dbl(0)))
        case "stopTurn":        turn.stop()
        case "cancelTurn":      turn.cancel()
        case "aiTranscribe":    turn.aiTranscribe(str(0))
        case "recB64":          turn.sendRecB64(str(0))
        case "playRec":         recPlayer.play(str(0))
        case "stopRec":         recPlayer.stop()
        case "log":             Diag.shared.log(str(0), str(1))
        case "debugInfo":       js("Host.onDebug&&Host.onDebug(\(json(Diag.shared.info())))")
        case "setDebug":
            if bool(0) {
                js("Host.onDebug&&Host.onDebug(\(json(Diag.shared.enable())))")
            } else {
                js("Host.onDebug&&Host.onDebug(\(json(Diag.shared.disable())))")
            }
        case "exportLog":       exportLogs()
        case "chat":            chatClient.chat(str(0), base: str(1), model: str(2),
                                                key: str(3), temp: dbl(4), tag: str(5))
        default: break
        }
    }

    // MARK: 导航限制

    /// 每条桥调用进日志（Key 只记长度，不进明文）
    private func logBridge(_ m: String, _ a: [Any]) {
        guard Diag.shared.isOn else { return }
        if m == "setAi" {
            let enabled = (a.first as? NSNumber)?.stringValue ?? "?"
            let keyLen = a.count > 3 ? "\(a[3])".count : 0
            Diag.shared.log("JS", "setAi enabled=" + enabled + " nargs=\(a.count)"
                            + " keyLen=\(keyLen) base=" + (a.count > 1 ? "\(a[1])" : "-"))
            return
        }
        Diag.shared.log("JS", m + " " + Diag.brief(a))
    }

    /// 导出日志：系统分享面板，可存到「文件」App / AirDrop / 发微信
    private func exportLogs() {
        let files = Diag.shared.recentFiles(limit: 5)
        guard !files.isEmpty else {
            let o: [String: Any] = ["ok": false, "msg": "还没有日志文件，先打开诊断日志录一段"]
            js("Host.onLogExport&&Host.onLogExport(\(json(o)))")
            return
        }
        Diag.shared.flush()
        var top: UIViewController = self
        while let p = top.presentedViewController { top = p }
        let av = UIActivityViewController(activityItems: files, applicationActivities: nil)
        av.completionWithItemsHandler = { [weak self] (_, done, _, err) in
            let o: [String: Any] = ["ok": err == nil && done,
                                    "msg": err?.localizedDescription ?? (done ? "" : "已取消"),
                                    "files": files.count]
            self?.js("Host.onLogExport&&Host.onLogExport(\(json(o)))")
        }
        if let pop = av.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        DispatchQueue.main.async { top.present(av, animated: true, completion: nil) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.request.url?.scheme == "app" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)   // 外部链接一律不跳（本应用也没有）
        }
    }

    // MARK: JS 注入

    func js(_ code: String) {
        if Thread.isMainThread {
            webView.evaluateJavaScript(code, completionHandler: nil)
        } else {
            DispatchQueue.main.async { self.webView.evaluateJavaScript(code, completionHandler: nil) }
        }
    }
}

// MARK: - 资源 scheme：app://local/ → Bundle/assets + Documents/rec

final class AssetSchemeHandler: NSObject, WKURLSchemeHandler {
    private final class Box {
        var cancelled = false
        var finished = false
    }
    private var boxes = [ObjectIdentifier: Box]()   // 只在主线程访问

    /// 解析 `Range: bytes=start-end`（也支持 `bytes=-N` 与 `bytes=N-`）。
    /// 返回 nil 表示没有 Range 或格式不认识 → 走 200 全量。
    private static func parseRange(_ header: String?, total: Int) -> (start: Int, end: Int)? {
        guard total > 0, let h = header else { return nil }
        let trimmed = h.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("bytes=") else { return nil }
        let first = trimmed.dropFirst("bytes=".count)
            .split(separator: ",", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? ""
        let parts = first.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let a = String(parts[0]).trimmingCharacters(in: .whitespaces)
        let b = String(parts[1]).trimmingCharacters(in: .whitespaces)
        var start = 0
        var end = total - 1
        if a.isEmpty {
            guard let n = Int(b), n > 0 else { return nil }
            start = max(0, total - n)
        } else {
            guard let n = Int(a), n >= 0 else { return nil }
            start = n
            if !b.isEmpty {
                guard let m = Int(b) else { return nil }
                end = min(m, total - 1)
            }
        }
        guard start <= end, start < total else { return nil }
        return (start, end)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let box = Box()
        boxes[ObjectIdentifier(task)] = box
        let url = task.request.url
        let rangeHeader = task.request.value(forHTTPHeaderField: "Range")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.resolve(url)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.boxes.removeValue(forKey: ObjectIdentifier(task))
                guard !box.cancelled, !box.finished else { return }
                let reqURL = url ?? URL(string: "app://local/")!
                switch result {
                case .ok(let data, let mime):
                    // <audio> 背后是 AVPlayer，它几乎一定会先发 Range 探测（bytes=0-1）。
                    // 只回 200 全量时 WKWebView 会把它当成不可 seek 的流，未压缩的 wav 尤其容易
                    // 直接解不出来 —— 用户看到的就是「回放失败」。这里补 206 Partial Content。
                    let total = data.count
                    if let rg = Self.parseRange(rangeHeader, total: total), rg.end >= rg.start {
                        let sub = data.subdata(in: rg.start..<(rg.end + 1))
                        let resp = HTTPURLResponse(url: reqURL, statusCode: 206, httpVersion: "HTTP/1.1",
                                                   headerFields: ["Content-Type": mime,
                                                                  "Content-Length": "\(sub.count)",
                                                                  "Content-Range": "bytes \(rg.start)-\(rg.end)/\(total)",
                                                                  "Accept-Ranges": "bytes",
                                                                  "Cache-Control": "no-cache"])!
                        task.didReceive(resp)
                        task.didReceive(sub)
                        task.didFinish()
                    } else {
                        let resp = HTTPURLResponse(url: reqURL, statusCode: 200, httpVersion: "HTTP/1.1",
                                                   headerFields: ["Content-Type": mime,
                                                                  "Content-Length": "\(total)",
                                                                  "Accept-Ranges": "bytes",
                                                                  "Cache-Control": "no-cache"])!
                        task.didReceive(resp)
                        task.didReceive(data)
                        task.didFinish()
                    }
                    box.finished = true
                case .notFound:
                    let resp = HTTPURLResponse(url: reqURL, statusCode: 404, httpVersion: "HTTP/1.1",
                                               headerFields: ["Content-Type": "text/plain"])!
                    task.didReceive(resp)
                    task.didReceive(Data())
                    task.didFinish()
                    box.finished = true
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // stop 可能在任意线程回调；只标记这一个任务
        let key = ObjectIdentifier(urlSchemeTask)
        DispatchQueue.main.async { [weak self] in
            self?.boxes[key]?.cancelled = true
        }
    }

    private enum Resolved { case ok(Data, String), notFound }

    private static func resolve(_ url: URL?) -> Resolved {
        var path = url?.path ?? ""
        if path.hasPrefix("/") { path.removeFirst() }
        if path.isEmpty { path = "index.html" }

        let fileURL: URL
        if path.hasPrefix("rec/") {
            // 录音：Documents/rec/…（不允许 ../ 跳出）
            if path.contains("..") { return .notFound }
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            fileURL = docs.appendingPathComponent(path)
        } else {
            // 静态资源：Bundle 内 assets/…
            if path.contains("..") { return .notFound }
            fileURL = URL(fileURLWithPath: Bundle.main.bundlePath).appendingPathComponent("assets/\(path)")
        }
        guard let data = try? Data(contentsOf: fileURL) else { return .notFound }
        return .ok(data, mime(of: path))
    }

    private static func mime(of p: String) -> String {
        let l = p.lowercased()
        if l.hasSuffix(".html") || l.hasSuffix(".htm") { return "text/html" }
        if l.hasSuffix(".css") { return "text/css" }
        if l.hasSuffix(".js") { return "application/javascript" }
        if l.hasSuffix(".json") { return "application/json" }
        if l.hasSuffix(".mp3") { return "audio/mpeg" }
        if l.hasSuffix(".wav") { return "audio/wav" }
        if l.hasSuffix(".png") { return "image/png" }
        if l.hasSuffix(".svg") { return "image/svg+xml" }
        if l.hasSuffix(".ico") { return "image/x-icon" }
        return "application/octet-stream"
    }
}

// MARK: - JSON 工具

func json(_ obj: Any) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: obj,
                                              options: [.sortedKeys]) else { return "{}" }
    return String(data: d, encoding: .utf8) ?? "{}"
}

// MARK: - 录音目录（TurnEngine 写、RecPlayer 读，共用一份）

func recDirectory() -> URL {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    let d = docs.appendingPathComponent("rec")
    if !FileManager.default.fileExists(atPath: d.path) {
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    }
    return d
}

// MARK: - 诊断日志
//
// 设置页的「诊断日志」开关：打开后把桥调用、录音、识别、回放、网络请求逐行
// 记进 Documents/debug/opi-<时间>.log；关掉时补一行汇总并关闭文件。
// 「导出日志」用系统分享面板存到「文件」App 或直接发出去。
// 只记状态与尺寸，不记录音内容；API Key 只记长度。

final class Diag: @unchecked Sendable {
    static let shared = Diag()

    private let lock = NSLock()
    private var on = false
    private var fh: FileHandle?
    private var fileName = ""
    private var pend = [String]()
    private var lines = 0
    private var bytes = 0
    private var errors = 0
    private var full = false
    private var t0 = Date()
    private var began = Date()
    private var lastFlush = Date()
    private static let maxBytes = 4 * 1024 * 1024
    private static let keepFiles = 6

    var isOn: Bool {
        lock.lock(); defer { lock.unlock() }
        return on
    }

    private func dir() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("debug")
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    private static func stampName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    private static func appVer() -> String {
        let v = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?"
        let b = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "?"
        return v + "(" + b + ")"
    }

    /// 当前音频会话/路由：回放没声音时，"是不是走了听筒、音量是不是 0" 一眼能看出来
    static func route() -> String {
        let s = AVAudioSession.sharedInstance()
        let outs = s.currentRoute.outputs.map { $0.portType.rawValue + "/" + $0.portName }
        let name = outs.isEmpty ? "-" : outs.joined(separator: ",")
        return "cat=" + s.category.rawValue + " vol=" + String(format: "%.2f", s.outputVolume) + " out=" + name
    }

    func enable() -> [String: Any] {
        lock.lock()
        if on { let i = infoLocked(); lock.unlock(); return i }
        let name = "opi-" + Diag.stampName() + ".log"
        let u = dir().appendingPathComponent(name)
        _ = FileManager.default.createFile(atPath: u.path, contents: nil)
        fh = FileHandle(forWritingAtPath: u.path)
        fileName = name
        pend.removeAll()
        lines = 0; bytes = 0; errors = 0; full = false
        t0 = Date(); began = Date(); lastFlush = Date()
        on = true

        logLocked("APP", "=== 诊断日志开始 ===")
        logLocked("APP", "版本 " + Diag.appVer() + " · iOS " + UIDevice.current.systemVersion
                          + " · " + UIDevice.current.model)
        logLocked("APP", "设备 " + UIDevice.current.name)
        logLocked("APP", "屏幕 " + "\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height))"
                          + " @" + "\(Int(UIScreen.main.scale))x")
        logLocked("APP", "语言 " + (Locale.preferredLanguages.first ?? "?")
                          + " · 时区 " + TimeZone.current.identifier)
        logLocked("APP", "音频 " + Diag.route())
        flushLocked()
        pruneLocked()
        let i = infoLocked()
        lock.unlock()
        return i
    }

    func disable() -> [String: Any] {
        lock.lock()
        if !on { let i = infoLocked(); lock.unlock(); return i }
        let secs = Int(Date().timeIntervalSince(began))
        logLocked("APP", "=== 诊断日志结束：共 " + "\(lines + pend.count) 行 · "
                          + "\(bytes) 字节 · 错误 \(errors) 条 · 记录 \(secs) 秒 ===")
        on = false
        flushLocked()
        try? fh?.close()
        fh = nil
        let i = infoLocked()
        lock.unlock()
        return i
    }

    func log(_ tag: String, _ msg: String) {
        lock.lock()
        if !on || full { lock.unlock(); return }
        logLocked(tag, msg)
        let need = pend.count >= 40 || Date().timeIntervalSince(lastFlush) > 0.8
        // 采集回调里也会打点，不能每条都落盘；错误行立刻刷，保证崩溃前也在文件里
        if need || tag.hasPrefix("ERR") { flushLocked() }
        lock.unlock()
    }

    private func logLocked(_ tag: String, _ msg: String) {
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        var m = msg.replacingOccurrences(of: "\n", with: " ⏎ ")
        if m.count > 1500 { m = String(m.prefix(1500)) + "…(截断)" }
        pend.append("+" + "\(ms)" + "ms [" + tag + "] " + m)
        if tag.hasPrefix("ERR") { errors += 1 }
    }

    private func flushLocked() {
        lastFlush = Date()
        guard let f = fh else { pend.removeAll(); return }
        if pend.isEmpty { return }
        var s = ""
        for l in pend { s += l + "\n" }
        lines += pend.count
        pend.removeAll()
        guard let d = s.data(using: .utf8) else { return }
        bytes += d.count
        do {
            try f.write(contentsOf: d)
            try? f.synchronize()
        } catch {
            full = true
            return
        }
        if bytes > Diag.maxBytes && !full {
            full = true
            let tip = "+" + "\(Int(Date().timeIntervalSince(t0) * 1000))"
                + "ms [APP] 日志达到 4MB 上限，后续不再记录\n"
            if let extra = tip.data(using: .utf8) {
                try? f.write(contentsOf: extra)
                bytes += extra.count
            }
        }
    }

    func flush() {
        lock.lock(); flushLocked(); lock.unlock()
    }

    private func infoLocked() -> [String: Any] {
        return ["on": on, "file": fileName, "lines": lines + pend.count,
                "bytes": bytes, "kb": (bytes + 1023) / 1024, "errs": errors, "full": full]
    }

    func info() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        return infoLocked()
    }

    /// 最近几份日志（新的在前），导出时一起交给分享面板
    func recentFiles(limit: Int) -> [URL] {
        var all = [URL]()
        if let list = try? FileManager.default.contentsOfDirectory(
            at: dir(), includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]) {
            for u in list where u.pathExtension == "log" { all.append(u) }
        }
        all.sort { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? Date.distantPast
            let db2 = (try? b.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? Date.distantPast
            return da > db2
        }
        if all.count > limit { all = Array(all.prefix(limit)) }
        return all
    }

    /// 只留最近 keepFiles 份，免得 Documents 越攒越大
    private func pruneLocked() {
        let all = recentFiles(limit: 200)
        if all.count <= Diag.keepFiles { return }
        for u in all.dropFirst(Diag.keepFiles) {
            try? FileManager.default.removeItem(at: u)
        }
    }

    /// 桥参数摘要：每项截断到 120 字，避免一条 chat 就把整段对话塞进日志
    static func brief(_ a: [Any]) -> String {
        var out = [String]()
        for v in a {
            var s: String
            if let x = v as? Bool { s = x ? "true" : "false" }
            else if let x = v as? String { s = x }
            else if let x = v as? NSNumber { s = x.stringValue }
            else { s = "\(v)" }
            s = s.replacingOccurrences(of: "\n", with: " ")
            if s.count > 120 { s = String(s.prefix(120)) + "…" }
            out.append(s.isEmpty ? "''" : s)
        }
        return out.joined(separator: " | ")
    }
}

// MARK: - 录音回放（AVAudioPlayer）
//
// 为什么不再用网页里的 <audio>：
//   1) WKWebView 对 app:// 自定义 scheme 不给 Range，未压缩 wav 被判成不可播放；
//   2) 改成 base64 + data URL 之后，play() 又必须落在「用户手势」的调用栈里，
//      而 base64 是异步回到前端的，手势早已失效 → 仍然间歇性「回放失败」。
// 原生播放既不看手势，也不经过 WebKit 的媒体栈，是这条链路上唯一稳的写法。

final class RecPlayer: NSObject, AVAudioPlayerDelegate {
    private weak var vc: ViewController?
    private var player: AVAudioPlayer?
    private var current = ""

    init(_ vc: ViewController) {
        self.vc = vc
        super.init()
    }

    private var js: (String) -> Void { return { [weak self] code in self?.vc?.js(code) } }

    func play(_ name: String) {
        let safe = (name as NSString).lastPathComponent
        stop()
        guard !safe.isEmpty, !safe.contains(".."), safe.hasSuffix(".wav") else {
            Diag.shared.log("ERR-PLAY", "文件名不合法 name=" + name)
            emit(ok: false, name: name, err: "录音文件名不合法", dur: 0)
            return
        }
        let f = recDirectory().appendingPathComponent(safe)
        let exists = FileManager.default.fileExists(atPath: f.path)
        var mem: Data? = nil
        if let t = vc?.turn { mem = t.cachedWav(safe) }
        var data: Data?
        var src = "file"
        if exists, let d = try? Data(contentsOf: f) {
            data = d
        } else if let m = mem {
            data = m
            src = "mem"
            let names = (try? FileManager.default.contentsOfDirectory(atPath: recDirectory().path)) ?? []
            Diag.shared.log("ERR-PLAY", "文件读不到，改用内存副本 " + f.path
                            + " exists=" + (exists ? "1" : "0")
                            + " dir=[" + names.joined(separator: ",") + "]")
        } else {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: recDirectory().path)) ?? []
            Diag.shared.log("ERR-PLAY", "读不到 " + f.path + " exists=" + (exists ? "1" : "0")
                            + " dir=[" + names.joined(separator: ",") + "]")
            emit(ok: false, name: safe, err: "录音文件不存在（可能已被清理）", dur: 0)
            return
        }
        guard let data = data else {
            emit(ok: false, name: safe, err: "录音文件读不出来", dur: 0)
            return
        }
        let head = data.prefix(12).map { String(format: "%02X", $0) }.joined(separator: " ")
        Diag.shared.log("PLAY", "name=" + safe + " src=" + src + " bytes=\(data.count) head=[" + head + "]")
        guard data.count > 44 else {
            emit(ok: false, name: safe, err: "录音文件是空的（\(data.count) 字节）", dur: 0)
            return
        }
        let riff = String(data: data.subdata(in: 0..<4), encoding: .ascii) ?? ""
        let wave = String(data: data.subdata(in: 8..<12), encoding: .ascii) ?? ""
        guard riff == "RIFF", wave == "WAVE" else {
            Diag.shared.log("ERR-PLAY", "WAV 头异常 riff=" + riff + " wave=" + wave)
            emit(ok: false, name: safe, err: "录音文件头损坏（不是 WAV）", dur: 0)
            return
        }
        let sess = AVAudioSession.sharedInstance()
        do { try sess.setActive(true) } catch {
            Diag.shared.log("ERR-PLAY", "会话激活失败 " + error.localizedDescription)
        }
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.volume = 1.0
            p.prepareToPlay()
            let started = p.play()
            Diag.shared.log("PLAY", "dur=" + String(format: "%.2f", p.duration) + "s play="
                            + (started ? "1" : "0") + " " + Diag.route())
            guard started else {
                emit(ok: false, name: safe, err: "系统拒绝播放（可能被其他音频占用）", dur: 0)
                return
            }
            player = p
            current = safe
            emit(ok: true, name: safe, err: "", dur: Int(p.duration * 1000))
        } catch {
            Diag.shared.log("ERR-PLAY", "AVAudioPlayer 初始化失败 " + error.localizedDescription)
            emit(ok: false, name: safe, err: "无法解码这段录音：" + error.localizedDescription, dur: 0)
        }
    }

    func stop() {
        guard let p = player else { return }
        let ms = Int(p.currentTime * 1000)
        let n = current
        p.stop()
        player = nil
        current = ""
        Diag.shared.log("PLAY", "stop name=" + n + " at=\(ms)ms")
        emitEnd(name: n, ms: ms)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let n = current
        let ms = Int(player.duration * 1000)
        self.player = nil
        current = ""
        Diag.shared.log("PLAY", "finished name=" + n + " ok=" + (flag ? "1" : "0") + " dur=\(ms)ms")
        emitEnd(name: n, ms: ms)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let n = current
        Diag.shared.log("ERR-PLAY", "decode name=" + n + " "
                        + (error?.localizedDescription ?? "-"))
        self.player = nil
        current = ""
        emit(ok: false, name: n, err: "解码出错", dur: 0)
    }

    private func emit(ok: Bool, name: String, err: String, dur: Int) {
        let o: [String: Any] = ["ok": ok, "name": name, "err": err, "dur": dur]
        js("Host.onRecPlay&&Host.onRecPlay(\(json(o)))")
    }

    private func emitEnd(name: String, ms: Int) {
        let o: [String: Any] = ["name": name, "ms": ms]
        js("Host.onRecPlayEnd&&Host.onRecPlayEnd(\(json(o)))")
    }
}

// MARK: - 录音回合引擎（对应 Android TurnController）

final class TurnEngine {
    private static let rate = 16000.0
    private static let recCap = 60 * 1024 * 1024   // 录音目录上限 60MB

    private weak var vc: ViewController?
    private var js: (String) -> Void { return { [weak self] code in self?.vc?.js(code) } }

    // 状态（与 Android 字段一一对应）
    private var recording = false
    private var pcmData = [Int16]()
    private let pcmLock = NSLock()
    private var t0: TimeInterval = 0
    private var voicedMs: Double = 0
    private var firstLoudAt: TimeInterval = 0
    private var lastLoudAt: TimeInterval = 0
    var autoStop = true
    private var expectedMs: Double = 3000
    private var seq = 0
    private var clipName: String?

    /// 刚录完那一段的 WAV 字节（内存副本）。
    /// 回放兜底：万一沙盒里的文件读不到（被清理 / 保护属性 / 名称不一致），
    /// 这一段仍然能放出来，用户不会又看到「回放失败」。
    private var lastWavName = ""
    private var lastWavData: Data?

    func cachedWav(_ name: String) -> Data? {
        return name == lastWavName ? lastWavData : nil
    }

    // 识别开关
    var asrEnabled = true
    var preferOnline = true
    private var aiEnabled = false
    private var aiBase = ""
    private var aiModel = ""
    private var aiKey = ""

    // 归一化统计（回报前端）
    private var lastGainDb = 0.0
    private var lastInPeakDb = -120.0
    private var lastOutPeakDb = -120.0
    private var lastRmsDb = -120.0

    // 音频引擎 + 识别
    private let engine = AVAudioEngine()
    private var outFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    /// 真实采集格式与 tap 次数：回报给前端诊断（iPad 上排查「录不到声音」全靠它）
    private var inRate: Double = 0
    private var inCh = 0
    private var tapCount = 0
    private var noiseFloor: Double = -1
    private var recognizer: SFSpeechRecognizer?
    private var recRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recTask: SFSpeechRecognitionTask?
    private var asrGot = false
    private var asrSeq = -1
    /// 设备端识别失败后，是否已经换在线再试过一次（避免来回重试）
    private var asrTriedOnline = false

    init(_ vc: ViewController) {
        self.vc = vc
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    // MARK: JS 调用的状态设置

    func setAi(_ enabled: Bool, _ base: String, _ model: String, _ key: String) {
        aiEnabled = enabled
        aiBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        aiModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        aiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func setClip(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        clipName = n.isEmpty ? nil : n
    }

    // MARK: 回合控制

    func start(_ expMs: Int) {
        expectedMs = expMs > 0 ? Double(expMs) : 3000
        if recording { stopRecording() }   // 上一轮没收尾先收掉
        if !hasMic() {
            js("Host.onPermission&&Host.onPermission(false)")
            js("Host.onError&&Host.onError('没有麦克风权限')")
            return
        }
        seq += 1
        let mySeq = seq
        t0 = Date().timeIntervalSince1970
        voicedMs = 0
        firstLoudAt = 0
        lastLoudAt = 0
        noiseFloor = -1
        pcmLock.lock(); pcmData = []; pcmLock.unlock()
        asrGot = !asrEnabled    // 不识别才视为已完成；识别与否由下面 startRecording 决定

        js("Host.onTurnStart&&Host.onTurnStart()")
        Diag.shared.log("REC", "start seq=" + "\(mySeq)" + " exp=" + "\(Int(expectedMs))"
                        + "ms asr=" + (asrEnabled ? "1" : "0") + " ai=" + (aiEnabled ? "1" : "0")
                        + " autoStop=" + (autoStop ? "1" : "0") + " clip=" + (clipName ?? "-"))
        startRecording(mySeq)
    }

    func stop() {
        if !recording {
            // 页面切走后状态不同步：也要回空结果，否则前端一直"识别中"
            let o: [String: Any] = ["url": "", "ms": 0, "voicedMs": 0, "err": "没有录到声音"]
            js("Host.onRecord&&Host.onRecord(\(json(o)))")
            return
        }
        let dur = (Date().timeIntervalSince1970 - t0) * 1000
        stopRecording()
        stopAsr()

        var data = [Int16]()
        pcmLock.lock(); data = pcmData; pcmData = []; pcmLock.unlock()

        var urlStr = ""
        var ms = dur
        var errMsg = ""
        if data.isEmpty {
            // 采不到样本时不再静默返回空 url（前端只会说一句「还没有录音」，无从排查）
            errMsg = "没有采集到音频（tap \(tapCount) 次，\(Int(inRate))Hz / \(inCh)ch）"
        } else {
            data = normalize(data)
            let dir = recDir()
            let name = clipName ?? ("turn\(seq)")
            let file = dir.appendingPathComponent("\(name).wav")
            if writeWav(data, to: file) {
                urlStr = "app://local/rec/\(name).wav"
                ms = Double(data.count) * 1000.0 / TurnEngine.rate
                // 练习模式只留最近一条；考试按题命名全部保留
                if clipName == nil {
                    prunePracticeKeep(file)
                }
                trimRecDir(dir)
                Diag.shared.log("WAV", "after prune " + file.lastPathComponent
                                + " exists=" + (FileManager.default.fileExists(atPath: file.path) ? "1" : "0"))
            } else {
                errMsg = "录音写入失败"
            }
        }
        let o: [String: Any] = [
            "url": urlStr,
            "ms": Int(ms.rounded()),
            "voicedMs": Int(voicedMs.rounded()),
            "gainDb": (lastGainDb * 10).rounded() / 10,
            "inPeakDb": (lastInPeakDb * 10).rounded() / 10,
            "outPeakDb": (lastOutPeakDb * 10).rounded() / 10,
            "rmsDb": (lastRmsDb * 10).rounded() / 10,
            "src": "MIC", "rate": 16000,
            "tap": tapCount, "inRate": Int(inRate), "inCh": inCh,
            "err": errMsg
        ]
        js("Host.onRecord&&Host.onRecord(\(json(o)))")
        Diag.shared.log("REC", "stop seq=" + "\(seq)" + " url=" + (urlStr.isEmpty ? "-" : urlStr)
                        + " ms=" + "\(Int(ms))" + " samples=" + "\(data.count)"
                        + " tap=" + "\(tapCount)" + " err=" + (errMsg.isEmpty ? "-" : errMsg))

        // 识别结果迟迟不来时兜底通知前端（endAudio 后最多再等 5s 出 final，这里留 6s）
        if asrEnabled && !aiEnabled {
            let mySeq = seq
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
                guard let self = self, mySeq == self.seq, !self.asrGot else { return }
                self.asrGot = true
                self.emitAsr(ok: false, text: "", msg: "语音识别超时，请重试或改用 AI 识别")
            }
        }
    }

    func cancel() {
        stopRecording()
        stopAsr(immediate: true)
    }

    /// 切后台 / 来电中断：半截数据丢掉并复位前端
    func hardStop() {
        let wasBusy = recording
        stopRecording()
        stopAsr(immediate: true)
        if wasBusy {
            pcmLock.lock(); pcmData = []; pcmLock.unlock()
            js("Host.onTurnAbort&&Host.onTurnAbort('录音被中断')")
        }
    }

    // MARK: 采集

    private var hasMic: () -> Bool = {
        AVAudioSession.sharedInstance().recordPermission == .granted
    }

    private func startRecording(_ mySeq: Int) {
        let sess = AVAudioSession.sharedInstance()
        do {
            try sess.setCategory(.playAndRecord, mode: .default,
                                 options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
            // 请系统直接按 16k 采集，能省掉一次重采样；设备不支持时系统会自动回落，不报错。
            try? sess.setPreferredSampleRate(16000)
            try sess.setActive(true)
        } catch {
            js("Host.onError&&Host.onError('音频会话启动失败：\(esc(error.localizedDescription))')")
            return
        }

        let input = engine.inputNode
        let inFmt = input.outputFormat(forBus: 0)
        guard inFmt.sampleRate > 0, inFmt.channelCount > 0 else {
            js("Host.onError&&Host.onError('录音设备初始化失败（采样率 \(Int(inFmt.sampleRate))、声道 \(inFmt.channelCount)）')")
            return
        }
        inRate = inFmt.sampleRate
        inCh = Int(inFmt.channelCount)
        outFormat = AVAudioFormat(standardFormatWithSampleRate: TurnEngine.rate, channels: 1)
        converter = outFormat.flatMap { AVAudioConverter(from: inFmt, to: $0) }
        tapCount = 0
        recording = true

        input.installTap(onBus: 0, bufferSize: 4096, format: inFmt) { [weak self] buffer, _ in
            guard let self = self, self.recording, mySeq == self.seq else { return }
            self.handleBuffer(buffer)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            recording = false
            input.removeTap(onBus: 0)
            js("Host.onError&&Host.onError('无法启动录音：\(esc(error.localizedDescription))')")
            return
        }

        // 系统识别与云端转写**同时**跑：云端优先由前端决定，失败时这份本机结果就是兜底。
        // 所以不再用 aiEnabled 把系统识别关掉（关掉就没了降级通道）。
        if asrEnabled, let rec = recognizer {
            asrGot = false
            asrTriedOnline = false
            startAsr(onDevice: rec.supportsOnDeviceRecognition)
        }
        // 把真实采集格式回报给前端（设置页「录音诊断」用得上）
        js("Host.onDiag&&Host.onDiag(\(json(["inRate": Int(inRate), "inCh": inCh, "tap": 0])))")
        Diag.shared.log("REC", "engine on inRate=" + "\(Int(inRate))" + " inCh=" + "\(inCh)"
                        + " asr=" + (recRequest == nil ? "0" : "1"))
    }

    private func stopRecording() {
        guard recording else { return }
        recording = false
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning { engine.stop() }
        converter = nil
    }

    /// 每个 tap 回调：统一降到 16k 单声道，一份数据同时给识别器、写文件、算电平
    private func handleBuffer(_ buffer: AVAudioPCMBuffer) {
        let f = to16k(buffer)
        guard !f.isEmpty else { return }
        tapCount += 1

        let n = f.count
        var samples = [Int16](repeating: 0, count: n)
        var sum = 0.0
        for i in 0..<n {
            let v = f[i]
            samples[i] = Int16(max(-32768, min(32767, (v * 32767).rounded())))
            sum += Double(v) * Double(v)
        }
        pcmLock.lock(); pcmData.append(contentsOf: samples); pcmLock.unlock()

        // 识别器拿到的是「和写文件完全同一批」16k 样本。
        // 之前是把原始 buffer 直接 append、靠识别器内部再转格式，
        // 一旦那一步不接受就整段静音 → 设备端识别器直接回 No speech detected。
        if let req = recRequest, let b16 = pcm16Buffer(samples) {
            req.append(b16)
        }

        let rms = (sum / Double(max(1, n))).squareRoot()
        let now = Date().timeIntervalSince1970
        // 底噪自适应（照搬 Android）：固定阈值在小声说话时永远判不出「在说话」，
        // 表现为电平条不动、静音检测不触发；按本机底噪浮动后，安静与嘈杂环境都能用。
        if noiseFloor < 0 { noiseFloor = rms }
        else if rms < noiseFloor { noiseFloor = noiseFloor * 0.7 + rms * 0.3 }
        else { noiseFloor = noiseFloor * 0.999 + rms * 0.001 }
        let voiceThr = max(0.0035, noiseFloor * 2.5)
        if rms > voiceThr {
            lastLoudAt = now
            if firstLoudAt == 0 { firstLoudAt = now }
            voicedMs += Double(n) * 1000.0 / TurnEngine.rate
        }
        let lv = min(1.0, rms * 9.0)
        js("Host.onLevel&&Host.onLevel(\(String(format: "%.3f", lv)))")

        let dur = (now - t0) * 1000
        let limit: Double = autoStop ? 20000 : 30000
        if dur > limit {
            DispatchQueue.main.async { self.stop() }
            return
        }
        // 自动模式（只用于 OPI 对话）：静音 3.5s 才收，1.2s 会把思考中的停顿腰斩。
        if autoStop && firstLoudAt > 0 && (now - lastLoudAt) > 3.5 && voicedMs > 600 {
            DispatchQueue.main.async { self.stop() }
            return
        }
        // 手动模式（练习 / 考试）：主控权交给用户再点一次，但仍留一道保险，
        // 人声结束 8 秒后自动收掉，免得忘点停止一路录到 30 秒上限。
        if !autoStop && firstLoudAt > 0 && (now - lastLoudAt) > 8.0 {
            DispatchQueue.main.async { self.stop() }
        }
    }

    /// 任意采集格式 → 16k 单声道 Float。
    /// 主路径手写线性插值：AVAudioEngine 采集默认就是 Float32，这条路上
    /// 完全不依赖 AVAudioConverter（它返回 nil 时以前会让整条链路静默失败）。
    private func to16k(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let n = Int(buffer.frameLength)
        let sr = buffer.format.sampleRate
        guard n > 0, sr > 0 else { return [] }

        if let ch = buffer.floatChannelData {
            let src = ch[0]
            if abs(sr - TurnEngine.rate) < 1 { return (0..<n).map { src[$0] } }
            let ratio = sr / TurnEngine.rate
            let outN = Int(Double(n) / ratio)
            guard outN > 0 else { return [] }
            var out = [Float](repeating: 0, count: outN)
            for i in 0..<outN {
                let pos = Double(i) * ratio
                let i0 = Int(pos)
                let frac = Float(pos - Double(i0))
                let s0 = src[min(i0, n - 1)]
                let s1 = src[min(i0 + 1, n - 1)]
                out[i] = s0 + (s1 - s0) * frac
            }
            return out
        }

        // 兜底：少数外接设备给的是 Int16，交给 AVAudioConverter
        guard let conv = converter, let outFmt = outFormat else { return [] }
        let cap = AVAudioFrameCount((Double(n) * TurnEngine.rate / sr).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: cap) else { return [] }
        var err: NSError?
        var consumed = false
        let st = conv.convert(to: out, error: &err) { _, s in
            if consumed { s.pointee = .noDataNow; return nil }
            consumed = true
            s.pointee = .haveData
            return buffer
        }
        if st == .error || err != nil || out.frameLength == 0 { return [] }
        guard let ch = out.floatChannelData else { return [] }
        return (0..<Int(out.frameLength)).map { ch[0][$0] }
    }

    /// Int16 PCM → 识别器可接受的 16k 单声道 buffer
    private func pcm16Buffer(_ pcm: [Int16]) -> AVAudioPCMBuffer? {
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                      sampleRate: TurnEngine.rate,
                                      channels: 1, interleaved: true),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(pcm.count)),
              let dst = buf.int16ChannelData?[0] else { return nil }
        buf.frameLength = AVAudioFrameCount(pcm.count)
        pcm.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { dst.update(from: base, count: pcm.count) }
        }
        return buf
    }

    // MARK: 系统识别（SFSpeechRecognizer）
    //
    // 两段式：先试**设备端**（requiresOnDeviceRecognition，不联网、不用开 Siri），
    // 失败（语言包没装 / 该语言不支持离线）就立刻换成系统在线识别再试一次。
    // 两段都失败时把 ok:false 抛给前端，由前端决定走云端转写还是人工判分。

    private func startAsr(onDevice: Bool) {
        guard let rec = recognizer else {
            emitAsr(ok: false, text: "", msg: "系统没有英语识别器")
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = false
        req.requiresOnDeviceRecognition = onDevice
        recRequest = req
        asrSeq = seq
        recTask = rec.recognitionTask(with: req) { [weak self] result, error in
            guard let self = self else { return }
            if self.asrSeq != self.seq || self.asrGot { return }
            if let r = result, r.isFinal {
                self.asrGot = true
                let t = r.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                self.emitAsr(ok: !t.isEmpty, text: t, msg: t.isEmpty ? "没有听清，请再说一遍" : "")
                return
            }
            guard let e = error else { return }
            let code = (e as NSError).code
            Diag.shared.log("ASR", "err code=" + "\(code)" + " onDevice=" + (onDevice ? "1" : "0")
                            + " " + e.localizedDescription)
            // 设备端失败（含 203/216 这类被系统直接取消的情况）→ 换在线重试一次。
            // 只有录音还在进行时才切换，避免用户主动停止时的 cancel 被误判。
            if onDevice && !self.asrTriedOnline && self.recording {
                self.asrTriedOnline = true
                self.recTask?.cancel()
                self.recTask = nil
                self.recRequest = nil
                self.startAsr(onDevice: false)
                return
            }
            // cancel/endAudio 引发的 203(Retry)/216(Cancelled) 不是真失败：
            // 忽略，交给 stop() 里的 4.5s 兜底超时
            if code == 203 || code == 216 { return }
            self.asrGot = true
            self.emitAsr(ok: false, text: "", msg: "识别失败：" + e.localizedDescription)
        }
    }

    private func stopAsr(immediate: Bool = false) {
        if immediate {
            // 切页 / 中断：结果已经没人要了，直接掐掉
            recRequest = nil
            recTask?.cancel()
            recTask = nil
            return
        }
        recRequest?.endAudio()
        recRequest = nil
        // 关键：endAudio 之后**不能**马上 cancel。
        // 识别器还要把残余音频跑完才会回调 final；之前是 endAudio + cancel 连着来，
        // final 结果被自己扔掉，前端只能干等到 4.5s 超时提示「识别超时」。
        let task = recTask
        recTask = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { task?.cancel() }
    }

    private func emitAsr(ok: Bool, text: String, msg: String) {
        Diag.shared.log("ASR", "ok=" + (ok ? "1" : "0") + " len=" + "\(text.count)"
                        + " text=" + text + " msg=" + (msg.isEmpty ? "-" : msg))
        let o: [String: Any] = [
            "ok": ok,
            "text": text,
            "alts": text.isEmpty ? [String]() : [text],
            "conf": -1,
            "msg": msg
        ]
        js("Host.onAsr&&Host.onAsr(\(json(o)))")
    }

    // MARK: AI 转写（对应 Android AiClient + aiTranscribe）

    func aiTranscribe(_ url: String) {
        if url.isEmpty {
            emitAi(ok: false, text: "", msg: "没有可用的录音文件", name: "")
            return
        }
        if !aiEnabled { emitAi(ok: false, text: "", msg: "AI 识别未开启", name: ""); return }
        if aiKey.isEmpty { emitAi(ok: false, text: "", msg: "还没有填 API Key", name: ""); return }
        if aiBase.isEmpty || aiModel.isEmpty {
            emitAi(ok: false, text: "", msg: "AI 接口地址或模型名没填", name: ""); return
        }
        let name = (url as NSString).lastPathComponent
        let file = recDir().appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else {
            emitAi(ok: false, text: "", msg: "录音文件不存在", name: name); return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let text = try AiClient.transcribe(file, base: self?.aiBase ?? "",
                                                   model: self?.aiModel ?? "", key: self?.aiKey ?? "")
                self?.emitAi(ok: true, text: text, msg: "", name: name)
            } catch {
                self?.emitAi(ok: false, text: "", msg: "AI 识别失败：\(error.localizedDescription)", name: name)
            }
        }
    }

    private func emitAi(ok: Bool, text: String, msg: String, name: String) {
        Diag.shared.log("AI-ASR", "ok=" + (ok ? "1" : "0") + " name=" + name
                        + " len=\(text.count)" + " msg=" + (msg.isEmpty ? "-" : msg))
        let o: [String: Any] = ["ok": ok, "text": text, "msg": msg, "ai": true, "name": name]
        js("Host.onAiAsr&&Host.onAiAsr(\(json(o)))")
    }

    /// 把录音读成 base64 交给前端。
    /// WKWebView 的 `<audio>` 加载自定义 scheme（app://）时拿不到 Range，
    /// 未压缩 wav 会被判成不可播放 —— 用户看到的就是「回放失败」。
    /// 改成前端用 data:audio/wav;base64 播放，彻底绕开 scheme 这一层。
    func sendRecB64(_ name: String) {
        let safe = (name as NSString).lastPathComponent
        guard !safe.isEmpty, !safe.contains("..") else {
            js("Host.onRecB64&&Host.onRecB64(\(json(["name": name, "b64": ""])))")
            return
        }
        let f = recDir().appendingPathComponent(safe)
        let mem = cachedWav(safe)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = (try? Data(contentsOf: f)) ?? (mem ?? Data())
            let b64 = data.base64EncodedString()
            Diag.shared.log("B64", "name=" + safe + " bytes=\(data.count) b64=\(b64.count)")
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.js("Host.onRecB64&&Host.onRecB64(\(json(["name": safe, "b64": b64])))")
            }
        }
    }

    // MARK: 录音清理（对应 Android prune / trimRecDir）

    private func recDir() -> URL {
        return recDirectory()
    }

    /// 只保留指定会话 id 的录音，其余 {prefix}* 的删掉
    func prune(_ prefix: String, keep keepIds: String, idParts: Int) {
        let keep = Set(keepIds.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty })
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: recDir(),
                                                      includingPropertiesForKeys: nil) else { return }
        for f in files {
            let n = f.lastPathComponent
            guard n.hasPrefix(prefix), n.hasSuffix(".wav") else { continue }
            var body = String(n.dropFirst(prefix.count).dropLast(4))
            var cut = body.count
            var ok = true
            for _ in 0..<idParts {
                guard let r = body.prefix(cut).lastIndex(of: "_") else { ok = false; break }
                cut = body.distance(from: body.startIndex, to: r)
            }
            if ok { body = String(body.prefix(cut)) }
            if !keep.contains(body) { try? fm.removeItem(at: f) }
        }
    }

    /// 练习模式：删掉除当前文件外的非考试录音。
    /// 用**文件名**比对，不用 URL 比对 —— `contentsOfDirectory` 返回的 URL
    /// 与 `appendingPathComponent` 拼出来的 URL 在个别系统上不相等，
    /// 那样会把刚写好的这一段当"旧录音"删掉（回放就变成"文件不存在"）。
    private func prunePracticeKeep(_ keep: URL) {
        let fm = FileManager.default
        let keepName = keep.lastPathComponent
        guard let files = try? fm.contentsOfDirectory(at: recDir(),
                                                      includingPropertiesForKeys: nil) else { return }
        for f in files where f.lastPathComponent != keepName && !f.lastPathComponent.hasPrefix("exam_") {
            try? fm.removeItem(at: f)
        }
    }

    /// 录音目录总量兜底：超 60MB 时从最老的 exam_*.wav 删到 48MB
    private func trimRecDir(_ dir: URL) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil),
              files.count >= 6 else { return }
        var total = 0
        var exams = [(URL, Date, Int)]()
        for f in files {
            let len = (try? fm.attributesOfItem(atPath: f.path)[.size] as? Int) ?? 0
            total += len
            if f.lastPathComponent.hasPrefix("exam_") {
                let date = (try? fm.attributesOfItem(atPath: f.path)[.modificationDate] as? Date) ?? Date()
                exams.append((f, date, len))
            }
        }
        if total <= TurnEngine.recCap { return }
        exams.sort { $0.1 < $1.1 }
        let low = TurnEngine.recCap * 4 / 5
        for (f, _, len) in exams {
            if total <= low { break }
            if (try? fm.removeItem(at: f)) != nil { total -= len }
        }
    }

    // MARK: 归一化（移植 Android TurnController.normalize：80Hz 高通 + 响度归一 + 软限幅）

    private func normalize(_ pcm: [Int16]) -> [Int16] {
        let n = pcm.count
        lastGainDb = 0
        lastInPeakDb = -120; lastOutPeakDb = -120; lastRmsDb = -120
        let sr = TurnEngine.rate
        if Double(n) < sr / 10 { return pcm }

        var x = [Double](repeating: 0, count: n)
        for i in 0..<n { x[i] = Double(pcm[i]) / 32768.0 }

        // 一阶高通 80Hz
        let a = exp(-2.0 * .pi * 80.0 / sr)
        var px = 0.0, py = 0.0, rawPeak = 0.0
        for i in 0..<n {
            let cur = a * (py + x[i] - px)
            px = x[i]; py = cur; x[i] = cur
            let av = Swift.abs(cur)
            if av > rawPeak { rawPeak = av }
        }
        lastInPeakDb = db(rawPeak)

        // 20ms 帧统计
        let frame = max(1, Int(sr / 50))
        let frames = max(1, n / frame)
        var fr = [Double](repeating: 0, count: frames)
        var fe = [Double](repeating: 0, count: frames)
        for f in 0..<frames {
            let st = f * frame, en = min(n, st + frame)
            var mx = 0.0, sum = 0.0
            for i in st..<en {
                let av = Swift.abs(x[i])
                if av > mx { mx = av }
                sum += x[i] * x[i]
            }
            fr[f] = mx
            fe[f] = (sum / Double(max(1, en - st))).squareRoot()
        }

        // 峰值参考取 98 分位
        let sortedPk = fr.sorted()
        let pkRef = sortedPk[min(frames - 1, Int(Double(frames) * 0.98))]

        // 语音帧门限：最响帧低 20dB
        let maxRms = fe.max() ?? 0
        let gate = max(0.00126, maxRms * 0.10)
        var voiced = fe.filter { $0 >= gate }
        if voiced.count < 3 {   // 几乎没说话，保持原样
            lastOutPeakDb = lastInPeakDb
            lastRmsDb = db(fe.reduce(0, +) / Double(max(1, fe.count)))
            return pcm
        }
        voiced.sort()
        let refRms = voiced[Int(Double(voiced.count) * 0.75)]

        let target = 0.15                       // ≈ -16 dBFS
        var gain = target / max(refRms, 1e-9)
        let peakCap = 0.97 / max(pkRef, 1e-9) * 2.0
        if gain > peakCap { gain = peakCap }
        if gain < 1.0 { gain = 1.0 }
        if gain > 79.0 { gain = 79.0 }
        lastGainDb = 20 * log10(gain)

        var out = [Int16](repeating: 0, count: n)
        var outPeak = 0.0
        for i in 0..<n {
            var v = x[i] * gain
            let av = Swift.abs(v)
            if av > 0.85 {                       // 0.85 以上 tanh 软饱和
                let z = (av - 0.85) / 0.15
                v = (v < 0 ? -1.0 : 1.0) * (0.85 + 0.15 * tanh(z * 1.2))
            }
            if v > 0.999 { v = 0.999 }
            if v < -0.999 { v = -0.999 }
            let a2 = Swift.abs(v)
            if a2 > outPeak { outPeak = a2 }
            out[i] = Int16(max(-32768, min(32767, (v * 32767).rounded())))
        }
        lastOutPeakDb = db(outPeak)
        lastRmsDb = db(min(0.99, refRms * gain))
        return out
    }

    private func db(_ amp: Double) -> Double {
        return amp <= 1e-9 ? -120.0 : 20 * log10(amp)
    }

    // MARK: WAV（16k / 16bit / 单声道，44 字节头）

    private func writeWav(_ pcm: [Int16], to url: URL) -> Bool {
        let dataLen = pcm.count * 2
        var d = Data(capacity: 44 + dataLen)
        func le32(_ v: Int) { d.append(UInt8(v & 0xff)); d.append(UInt8((v >> 8) & 0xff))
                               d.append(UInt8((v >> 16) & 0xff)); d.append(UInt8((v >> 24) & 0xff)) }
        d.append(contentsOf: [UInt8]("RIFF".utf8))
        le32(36 + dataLen)
        d.append(contentsOf: [UInt8]("WAVE".utf8))
        d.append(contentsOf: [UInt8]("fmt ".utf8))
        le32(16)
        d.append(1); d.append(0)          // PCM
        d.append(1); d.append(0)          // 单声道
        le32(16000); le32(32000)
        d.append(2); d.append(0)          // block align
        d.append(16); d.append(0)         // 16 bit
        d.append(contentsOf: [UInt8]("data".utf8))
        le32(dataLen)
        if pcm.count > 0 {
            pcm.withUnsafeBufferPointer { buf in
                d.append(UnsafeBufferPointer(start: UnsafeRawPointer(buf.baseAddress!)
                                                .assumingMemoryBound(to: UInt8.self),
                                             count: dataLen))
            }
        }
        do {
            try d.write(to: url)
            // 内存留一份：文件被清理 / 读不到时回放还能用（见 cachedWav）
            if d.count <= 4 * 1024 * 1024 {
                lastWavName = url.lastPathComponent
                lastWavData = d
            }
            Diag.shared.log("WAV", "write " + url.lastPathComponent + " bytes=\(d.count) ok=1")
            return true
        } catch {
            Diag.shared.log("ERR-WAV", "写盘失败 " + url.path + " · " + error.localizedDescription)
            return false
        }
    }
}

// MARK: - ChatClient（对应 Android ChatClient：OpenAI 兼容 /chat/completions）

final class ChatClient {
    private weak var vc: ViewController?
    private var busy = false

    init(_ vc: ViewController) { self.vc = vc }

    func chat(_ messagesJson: String, base: String, model: String, key: String,
              temp: Double, tag: String) {
        if busy {
            emit(ok: false, text: "", msg: "上一个请求还没返回，请稍等", tag: tag); return
        }
        if key.trimmingCharacters(in: .whitespaces).isEmpty {
            emit(ok: false, text: "", msg: "还没有配置对话模型的 API Key", tag: tag); return
        }
        if base.trimmingCharacters(in: .whitespaces).isEmpty ||
           model.trimmingCharacters(in: .whitespaces).isEmpty {
            emit(ok: false, text: "", msg: "对话模型的接口地址或模型名没有填", tag: tag); return
        }
        guard let msgs = try? JSONSerialization.jsonObject(with: Data(messagesJson.utf8)),
              (msgs as? [[String: Any]]) != nil else {
            emit(ok: false, text: "", msg: "对话内容格式错误", tag: tag); return
        }
        busy = true
        vc?.js("window.__chatBusy=true")

        let payload: [String: Any] = [
            "model": model.trimmingCharacters(in: .whitespaces),
            "messages": msgs,
            "temperature": temp > 0 ? temp : 0.4,
            "stream": false
        ]
        var b = base.trimmingCharacters(in: .whitespaces)
        while b.hasSuffix("/") { b.removeLast() }
        let endpoint = b.hasSuffix("/chat/completions") ? b : b + "/chat/completions"
        guard let url = URL(string: endpoint) else {
            finish(ok: false, text: "", msg: "接口地址不合法", tag: tag); return
        }

        var req = URLRequest(url: url, timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key.trimmingCharacters(in: .whitespaces))", forHTTPHeaderField: "Authorization")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            if let err = err {
                self.finish(ok: false, text: "", msg: "对话模型请求失败：" + err.localizedDescription, tag: tag)
                return
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: data ?? Data(), encoding: .utf8) ?? ""
            if !(200..<300).contains(code) {
                let hint = String(body.prefix(200))
                self.finish(ok: false, text: "", msg: "HTTP \(code) \(hint)", tag: tag)
                return
            }
            guard let j = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else {
                self.finish(ok: false, text: "", msg: "接口没有返回回复内容", tag: tag); return
            }
            // choices 可能是对象或数组，可能包在 data 里
            var text = ""
            var choices: Any? = j["choices"]
            if choices == nil, let dd = j["data"] as? [String: Any] { choices = dd["choices"] }
            if let c1 = choices as? [String: Any],
               let m = c1["message"] as? [String: Any],
               let t = m["content"] as? String, !t.isEmpty { text = t }
            if text.isEmpty, let c2 = choices as? [[String: Any]], let m = c2.first?["message"] as? [String: Any],
               let t = m["content"] as? String, !t.isEmpty { text = t }
            if text.isEmpty {
                self.finish(ok: false, text: "", msg: "接口没有返回回复内容", tag: tag)
            } else {
                self.finish(ok: true, text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                            msg: "", tag: tag)
            }
        }.resume()
    }

    private func finish(ok: Bool, text: String, msg: String, tag: String) {
        busy = false
        vc?.js("window.__chatBusy=false")
        emit(ok: ok, text: text, msg: msg, tag: tag)
    }

    private func emit(ok: Bool, text: String, msg: String, tag: String) {
        let o: [String: Any] = ["ok": ok, "text": text, "msg": msg, "tag": tag]
        vc?.js("Host.onChat&&Host.onChat(\(json(o)))")
    }
}

// MARK: - AiClient（对应 Android AiClient：/audio/transcriptions multipart）

enum AiClient {
    static func transcribe(_ wav: URL, base: String, model: String, key: String) throws -> String {
        var b = base.trimmingCharacters(in: .whitespaces)
        while b.hasSuffix("/") { b.removeLast() }
        let endpoint = b.hasSuffix("/audio/transcriptions") ? b : b + "/audio/transcriptions"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "icao", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "接口地址不合法"])
        }
        let boundary = "----ICAO900\(Int(Date().timeIntervalSince1970 * 1000))"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", model)
        field("language", "en")
        field("prompt", "Aviation radiotelephony. Flight levels, headings, frequencies, QNH, "
                         + "runway numbers, ICAO alphabet, standard phraseology.")
        body.append(Data(("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; "
                         + "filename=\"clip.wav\"\r\nContent-Type: audio/wav\r\n\r\n").utf8))
        body.append(try Data(contentsOf: wav))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let sem = DispatchSemaphore(value: 0)
        var outText = ""
        var outErr: Error? = nil
        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            if let err = err { outErr = err; return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let bodyStr = String(data: data ?? Data(), encoding: .utf8) ?? ""
            if !(200..<300).contains(code) {
                outErr = NSError(domain: "icao", code: 2,
                                 userInfo: [NSLocalizedDescriptionKey: "HTTP \(code) \(String(bodyStr.prefix(160)))"])
                return
            }
            guard let j = try? JSONSerialization.jsonObject(with: Data(bodyStr.utf8)) as? [String: Any] else {
                outErr = NSError(domain: "icao", code: 3,
                                 userInfo: [NSLocalizedDescriptionKey: "接口没有返回文本"])
                return
            }
            var text = j["text"] as? String ?? ""
            if text.isEmpty, let d = j["data"] as? [String: Any] { text = d["text"] as? String ?? "" }
            if text.isEmpty {
                outErr = NSError(domain: "icao", code: 3,
                                 userInfo: [NSLocalizedDescriptionKey: "接口没有返回文本"])
            } else {
                outText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }.resume()
        sem.wait()
        if let e = outErr { throw e }
        return outText
    }
}

// MARK: - 工具

private func esc(_ s: String) -> String {
    return s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
}
