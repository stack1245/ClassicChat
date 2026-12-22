import Cocoa

let pid = Int32(CommandLine.arguments[1])!
let action = CommandLine.arguments[2]
guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "io.github.stack1245.classicchat",
      AXIsProcessTrusted(), CGPreflightPostEventAccess() else { exit(1) }

func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success else { return nil }
    return value
}
func children(_ item: AXUIElement) -> [AXUIElement] {
    attribute(item, "AXChildren") as? [AXUIElement] ?? []
}
let root = AXUIElementCreateApplication(pid)
func find(_ item: AXUIElement, role: String, depth: Int = 0) -> AXUIElement? {
    if attribute(item, "AXRole") as? String == role { return item }
    if depth >= 16 { return nil }
    for child in children(item) {
        if let match = find(child, role: role, depth: depth + 1) { return match }
    }
    return nil
}
func focusedWeb() -> AXUIElement? {
    guard let window = attribute(root, "AXFocusedWindow") else { return nil }
    return find(window as! AXUIElement, role: "AXWebArea")
}
func chatControl() -> AXUIElement? {
    guard let web = focusedWeb(), let url = attribute(web, "AXURL") as? URL,
          url.scheme == "https", url.host == "chatgpt.com" else { return nil }
    return find(web, role: "AXButton")
}
if action == "toggle" {
    for down in [true,false] {
        let key = CGEvent(keyboardEventSource: nil, virtualKey: 49, keyDown: down)!
        key.flags = .maskAlternate
        key.post(tap: .cghidEventTap)
        usleep(100_000)
    }
    sleep(2)
    exit(0)
}
if action.hasPrefix("write-") || action.hasPrefix("read-") {
    let mini = action.hasSuffix("-mini")
    let expectedMini = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] == "mini" : mini
    let draft = expectedMini ? "mini draft 456" : "main draft 123"
    guard let focus = attribute(root, "AXFocusedWindow"),
          let bounds = attribute(focus as! AXUIElement, "AXSize"),
          let web = focusedWeb(), let url = attribute(web, "AXURL") as? URL,
          url.scheme == "https", url.host == "chatgpt.com",
          let editor = find(web, role: "AXTextArea") else { fatalError("No focused ChatGPT editor in \(action)") }
    var size = CGSize.zero
    guard AXValueGetValue(bounds as! AXValue, .cgSize, &size),
          size.width == (mini ? 440 : 912) else { fatalError("Unexpected window \(size)") }
    func command(_ code: CGKeyCode) {
        for down in [true,false] {
            let key = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
            key.flags = .maskCommand
            key.postToPid(pid)
            usleep(100_000)
        }
        usleep(400_000)
    }
    let board = NSPasteboard.general
    guard AXUIElementSetAttributeValue(editor, "AXFocused" as CFString, kCFBooleanTrue) == .success else { fatalError("Cannot focus editor") }
    usleep(300_000)
    if action.hasPrefix("write-") {
        command(0) // Replace any draft restored by the site.
        if mini {
            board.clearContents()
            command(8)
            print("Mini initially mirrors main: \(board.string(forType: .string) == "main draft 123")")
            fflush(stdout)
        }
        board.clearContents()
        board.setString(draft, forType: .string)
        command(9) // V
    }
    board.clearContents()
    command(0) // A
    command(8) // C
    let copied = board.string(forType: .string)
    guard copied == draft else { fatalError("Draft mismatch \(action) length=\(copied?.count ?? -1) other=\(copied == (mini ? "main draft 123" : "mini draft 456"))") }
    print("PASS installed \(action) copy round trip")
    exit(0)
}
if action == "login-Google" || action == "login-Apple" || action == "cancel-login" {
    let provider = String(action.dropFirst(6))
    let hosts = provider == "Google" ? ["accounts.google.com"] : ["appleid.apple.com", "account.apple.com"]
    let mini = CommandLine.arguments[3] == "mini"
    guard let focus = attribute(root, "AXFocusedWindow"),
          let bounds = attribute(focus as! AXUIElement, "AXSize") else { fatalError("Missing window") }
    var size = CGSize.zero
    guard AXValueGetValue(bounds as! AXValue, .cgSize, &size),
          size.width == (mini ? 440 : 912) else { fatalError("Unexpected window \(size)") }
    func match(_ item: AXUIElement, _ labels: [String], _ depth: Int = 0) -> AXUIElement? {
        let role = attribute(item, "AXRole") as? String
        if labels.isEmpty && role == "AXTextField" {
            guard attribute(item, "AXEnabled") as? Bool == true,
                  attribute(item, "AXSubrole") as? String != "AXSecureTextField",
                  let rect = attribute(item, "AXSize") else { return nil }
            var field = CGSize.zero
            if AXValueGetValue(rect as! AXValue, .cgSize, &field), field.width > 0, field.height > 0 { return item }
        }
        if role == "AXButton" || role == "AXLink" {
            for key in ["AXTitle","AXDescription"] {
                if let name = attribute(item, key) as? String,
                   labels.contains(name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")) { return item }
            }
        }
        if depth < 28 {
            for child in children(item) {
                if let found = match(child, labels, depth+1) { return found }
            }
        }
        return nil
    }
    func waitFor(_ stage: String, _ domains: [String], _ labels: [String]) -> AXUIElement {
        for _ in 0..<50 {
            if let web = focusedWeb(), let url = attribute(web, "AXURL") as? URL,
               url.scheme == "https", domains.contains(url.host ?? ""), let element = match(web, labels) {
                return element
            }
            usleep(300_000)
        }
        fatalError("Missing \(stage)")
    }
    let loginLabels = ["Log in","Log In"]
    if action == "cancel-login" {
        let login = waitFor("login entry", ["chatgpt.com"], loginLabels)
        guard AXUIElementPerformAction(login, kAXPressAction as CFString) == .success else { exit(1) }
        let choices = ["Continue with Google","Continue with Apple"]
        _ = waitFor("login dialog", ["chatgpt.com"], choices)
        for down in [true,false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)!.postToPid(pid)
            usleep(100_000)
        }
        for _ in 0..<50 {
            if let current = attribute(root, "AXFocusedWindow"), CFEqual(current, focus),
               let web = focusedWeb(), let url = attribute(web, "AXURL") as? URL,
               url.scheme == "https", url.host == "chatgpt.com",
               match(web, choices) == nil, match(web, loginLabels) != nil,
               find(web, role: "AXTextArea") != nil {
                print("PASS login dismissed in original chat window")
                exit(0)
            }
            usleep(300_000)
        }
        fatalError("Login did not return to the original chat editor")
    }
    for labels in [loginLabels,[provider,"Continue with "+provider,"Sign in with "+provider]] {
        let button = waitFor(labels[0], ["chatgpt.com"], labels)
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { exit(1) }
        print("Pressed \(labels[0])")
        usleep(800_000)
    }
    _ = waitFor("provider field", hosts, [])
    print("PASS installed \(CommandLine.arguments[3]) \(provider) account input")
    exit(0)
}
if action == "cancelPermission" {
    func labeled(_ element: AXUIElement, _ label: String, depth: Int = 0) -> AXUIElement? {
        if attribute(element, "AXTitle") as? String == label || attribute(element, "AXValue") as? String == label { return element }
        if depth < 6 {
            for child in children(element) {
                if let match = labeled(child, label, depth: depth + 1) { return match }
            }
        }
        return nil
    }
    guard let focus = attribute(root, "AXFocusedWindow") else { fatalError("Missing permission alert") }
    let dialog = focus as! AXUIElement
    guard labeled(dialog, "Screen recording permission required") != nil,
          labeled(dialog, "Open System Settings") != nil,
          let cancel = labeled(dialog, "Cancel"),
          AXUIElementPerformAction(cancel, kAXPressAction as CFString) == .success else {
        fatalError("Could not confirm and dismiss permission alert")
    }
    print("PASS capture permission alert and cancel")
    exit(0)
}
if action == "escape" {
    for down in [true, false] {
        CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)!.post(tap: .cghidEventTap)
        usleep(100_000)
    }
    usleep(400_000)
    exit(0)
}
let previous = action == "Reload" ? chatControl() : nil
if action == "Reload" {
    guard let previous else { fatalError("No loaded ChatGPT button") }
    usleep(500_000)
    guard let stable = chatControl(), CFEqual(previous, stable) else { fatalError("Unstable initial button") }
}
guard let extras = attribute(root, "AXExtrasMenuBar") else { fatalError("No extras menu bar") }
let icons = children(extras as! AXUIElement)
guard icons.count == 1, let icon = icons.first,
      let position = attribute(icon, "AXPosition"), let size = attribute(icon, "AXSize")
else { fatalError("Expected one status item, found \(icons.count)") }
var point = CGPoint.zero
var extent = CGSize.zero
guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
      AXValueGetValue(size as! AXValue, .cgSize, &extent) else { exit(1) }
point.x += extent.width / 2
point.y += extent.height / 2
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)!.post(tap: .cghidEventTap)
usleep(400_000)
var hit: AXUIElement?
guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
      let target = hit, CFEqual(target, icon) else { fatalError("Status icon hit test failed") }
for type in [CGEventType.rightMouseDown, .rightMouseUp] {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .right)!
    event.setIntegerValueField(.mouseEventClickState, value: 1)
    event.post(tap: .cghidEventTap)
    usleep(100_000)
}
let expected = ["Copy app info: ClassicChat 1.0.0", "Reload", "Open ClassicChat window",
                "Open companion window", "Take Screenshot…", "Main Window Always on Top",
                "Classic Mode", "Settings…", "Log Out", "Quit ClassicChat"]
for _ in 0..<30 {
    usleep(100_000)
    let items = children(icon).flatMap(children)
    if items.isEmpty { continue }
    let labels = items.map { attribute($0, "AXTitle") as? String ?? "" }
    guard labels == expected, let index = labels.firstIndex(of: action) else {
        fatalError("Unexpected tray menu \(labels)")
    }
    guard AXUIElementPerformAction(items[index], kAXPressAction as CFString) == .success else {
        fatalError("Menu action failed")
    }
    print("PASS tray order and press \(action)")
    if let previous {
        for _ in 0..<80 {
            usleep(250_000)
            if attribute(previous, "AXRole") == nil, let current = chatControl(), !CFEqual(previous, current) {
                print("PASS tray replaced ChatGPT button on reload")
                exit(0)
            }
        }
        fatalError("Reload did not replace ChatGPT content")
    }
    if action == "Settings…" {
        for _ in 0..<40 {
            usleep(250_000)
            if let web = focusedWeb(), let url = attribute(web, "AXURL") as? URL,
               url.path == "/settings.html", find(web, role: "AXCheckBox") != nil {
                print("PASS tray focused settings controls")
                exit(0)
            }
        }
        fatalError("Settings controls unavailable")
    }
    exit(0)
}
let roles = children(root).map { attribute($0, "AXRole") as? String ?? "" }
fatalError("No tray menu at \(point), icon children \(children(icon).count), roles \(roles)")
