import Cocoa

// Use only the isolated hosted desktop with the chat windows closed.
guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
      CGPreflightPostEventAccess() else { exit(1) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.screens[0]
print("Selection display \(screen.frame) capture access \(CGPreflightScreenCaptureAccess())")
fflush(stdout)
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
        var events: [(CGEventType, CGFloat, CGFloat)] = [
            (.mouseMoved, 160, 180), (.leftMouseDown, 160, 180)]
        events.append((.leftMouseDragged, 161, 181))
        for step in 1...39 {
            events.append((.leftMouseDragged, CGFloat(160 + 4*step), CGFloat(180 + 3*step)))
        }
        events.append((.leftMouseDragged, 319, 299))
        events.append((.leftMouseUp, 319, 299))
        for (kind, x, y) in events {
            let event = CGEvent(mouseEventSource: nil, mouseType: kind,
                                mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!
            if kind == .leftMouseDragged {
                event.setIntegerValueField(.mouseEventDeltaX, value: 4)
                event.setIntegerValueField(.mouseEventDeltaY, value: 3)
            }
            event.post(tap: .cghidEventTap)
            usleep(kind == .leftMouseDragged ? 20_000 : 150_000)
        }
        return
    }
    guard board.changeCount != generation, let data = board.data(forType: .png) ?? board.data(forType: .tiff),
          let bitmap = NSBitmapImageRep(data: data) else { return }
    let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
    print("Selection dimensions \(w)x\(h) scale \(scale)")
    fflush(stdout)
    for y in [h/4, h/2, 3*h/4] {
        let left = bitmap.colorAt(x: w/4, y: y)!.usingColorSpace(.sRGB)!
        let right = bitmap.colorAt(x: 3*w/4, y: y)!.usingColorSpace(.sRGB)!
        print("Selection samples \(left) \(right)")
        fflush(stdout)
        guard left.redComponent > 0.85, left.blueComponent < 0.15,
              right.blueComponent > 0.85, right.redComponent < 0.15 else { fatalError("Wrong colors") }
    }
    guard w == 160 * scale, h == 120 * scale else { fatalError("Unexpected selection \(w)x\(h)") }
    board.clearContents()
    print("PASS selected fixture \(w)x\(h) with red and blue halves")
    exit(0)
}
app.run()
