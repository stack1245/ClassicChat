import AppKit
import WebKit

func read(_ file: String) throws -> String {
    try String(contentsOfFile: file, encoding: .utf8)
}
func quote(_ text: String) throws -> String {
    String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
}

@MainActor
final class Check: NSObject, WKNavigationDelegate {
    let view = WKWebView()
    func start() throws {
        view.navigationDelegate = self
        view.loadHTMLString(try read("tests/strict.html"), baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            do {
                if webView.url?.lastPathComponent == "settings.html" {
                    let result = try await webView.callAsyncJavaScript(
                        read("tests/mac-settings.js"), arguments: [:], in: nil, contentWorld: .page)
                    guard result as? Bool == true else { exit(1) }
                    print("PASS WKWebView Option and Command shortcut display, recording and storage")
                    exit(0)
                }
                let origin = try await webView.evaluateJavaScript("location.origin") as! String
                let script = try read("ui/classic.js")
                    .replacingOccurrences(of: "__ORIGIN__", with: quote(origin))
                    .replacingOccurrences(of: "__CSS__", with: quote(read("ui/classic.css")))
                let check = try read("tests/strict-check.js")
                for enabled in [false,true,true,false,true,false] {
                    let flag = String(enabled)
                    let evaluate = script.replacingOccurrences(of: "__ENABLED__", with: flag)
                        + "\n" + check.replacingOccurrences(of: "__EXPECTED__", with: flag)
                    let passed = try await webView.evaluateJavaScript(evaluate)
                    guard (passed as? Bool) == true else {
                        print("FAIL WKWebView strict CSP enabled=\(flag)")
                        exit(1)
                    }
                }
                print("PASS WKWebView strict CSP fallback, protected content and cleanup")
                let settings = URL(fileURLWithPath: "ui/settings.html").standardizedFileURL
                let stub = """
                window.qaPrefs = {macKeyNames:true, shortcut:'Alt+Space', activeShortcut:'Ctrl+Alt+Space',
                  launcherTarget:'mini', appVersion:'1.0.0'};
                window.__TAURI__ = {event:{listen:async()=>{}},core:{invoke:async(name,args)=>{
                  if(name==='update_settings') Object.assign(window.qaPrefs,args.patch);
                  return {...window.qaPrefs};
                }}};
                """
                webView.configuration.userContentController.addUserScript(
                    WKUserScript(source: stub, injectionTime: .atDocumentStart, forMainFrameOnly: true))
                webView.loadFileURL(settings, allowingReadAccessTo: settings.deletingLastPathComponent())
            } catch { print(error); exit(1) }
        }
    }
}
@main
struct Probe {
    @MainActor
    static func main() throws {
        let app = NSApplication.shared
        let probe = Check()
        try probe.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { exit(2) }
        withExtendedLifetime(probe) { app.run() }
    }
}
