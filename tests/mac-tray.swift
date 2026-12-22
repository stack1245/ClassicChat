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
    exit(0)
}
let roles = children(root).map { attribute($0, "AXRole") as? String ?? "" }
fatalError("No tray menu at \(point), icon children \(children(icon).count), roles \(roles)")
