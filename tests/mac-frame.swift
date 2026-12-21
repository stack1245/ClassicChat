import Cocoa

let pid = Int32(CommandLine.arguments[1])!
let app = NSRunningApplication(processIdentifier: pid)!
guard let bundle = app.bundleURL,
      Bundle(url: bundle)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == CommandLine.arguments[2]
else { fatalError("Unexpected running version") }
let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String:Any]]
let frames = rows.compactMap { row -> [Double]? in
    guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
          let bounds = row[kCGWindowBounds as String] as? [String:Double],
          let x = bounds["X"], let y = bounds["Y"],
          let width = bounds["Width"], let height = bounds["Height"],
          width >= 320, height >= 320 else { return nil }
    return [x, y, width, height]
}
guard frames.count == 1 else { fatalError("Expected one main window") }
print(frames[0])
exit(app.terminate() ? 0 : 1)
