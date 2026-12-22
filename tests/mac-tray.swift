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
