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
                exit(0)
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
