import Cocoa

// Use only the isolated hosted desktop with the chat windows closed.
guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
      CGPreflightPostEventAccess() else { exit(1) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.screens[0]
let scale = Int(screen.backingScaleFactor)
let frame = NSRect(x: 80, y: screen.frame.height - 360, width: 320, height: 240)
let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
window.level = .floating
window.backgroundColor = .red
let right = NSView(frame: NSRect(x: 160, y: 0, width: 160, height: 240))
right.wantsLayer = true
right.layer?.backgroundColor = NSColor.blue.cgColor
window.contentView!.addSubview(right)
window.orderFrontRegardless()
CGWarpMouseCursorPosition(CGPoint(x: 160, y: 180))
let board = NSPasteboard.general
board.clearContents()
board.setString("before-selection", forType: .string)
let generation = board.changeCount
let signal = CommandLine.arguments[1]
let deadline = Date(timeIntervalSinceNow: 40)
var sent = false
Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
    if Date() > deadline { fatalError("No selection image, clipboard types: \(board.types ?? [])") }
    if !sent {
        guard FileManager.default.fileExists(atPath: signal) else { return }
        guard window.isVisible, window.frame == frame else { fatalError("Fixture moved") }
        sent = true
        let events: [(CGEventType, CGFloat, CGFloat)] = [
            (.mouseMoved, 160, 180), (.leftMouseDown, 160, 180),
            (.leftMouseDragged, 240, 240), (.leftMouseDragged, 320, 300),
            (.leftMouseUp, 320, 300)
        ]
        for (kind, x, y) in events {
            print("Selection pointer before \(kind.rawValue): \(CGEvent(source: nil)!.location)")
            fflush(stdout)
            let event = CGEvent(mouseEventSource: nil, mouseType: kind,
                                mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!
            event.post(tap: .cghidEventTap)
            usleep(150_000)
        }
        return
    }
    guard board.changeCount != generation, let image = NSImage(pasteboard: board),
          let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return }
    let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
    print("Selection dimensions \(w)x\(h) scale \(scale)")
    fflush(stdout)
    for y in [h/4, h/2, 3*h/4] {
        let left = bitmap.colorAt(x: w/4, y: y)!.usingColorSpace(.sRGB)!
        let right = bitmap.colorAt(x: 3*w/4, y: y)!.usingColorSpace(.sRGB)!
        guard left.redComponent > 0.85, left.blueComponent < 0.15,
              right.blueComponent > 0.85, right.redComponent < 0.15 else { fatalError("Wrong colors") }
    }
    guard w == 160 * scale, h == 120 * scale else { fatalError("Unexpected selection \(w)x\(h)") }
    board.clearContents()
    print("PASS selected fixture \(w)x\(h) with red and blue halves")
    exit(0)
}
app.run()
