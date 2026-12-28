import AppKit
import ApplicationServices

// Reports only booleans and counts. Runs on the CI runner only.
precondition(ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true", "CI only")
print("AXIsProcessTrusted:", AXIsProcessTrusted())
print("CGPreflightScreenCaptureAccess:", CGPreflightScreenCaptureAccess())
let done = DispatchSemaphore(value: 0)
var pid: pid_t = 0
NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Calculator.app"),
                                   configuration: .init()) { app, error in
    pid = app?.processIdentifier ?? 0
    if let error { print("open failed:", error) }
    done.signal()
}
done.wait()
sleep(5)
var value: CFTypeRef?
let status = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
print("AXWindows status:", status.rawValue, "count:", (value as? [AXUIElement])?.count ?? 0)
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
let mine = windows.first { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
if let id = mine?[kCGWindowNumber as String] as? Int {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-o", "-l", "\(id)", "probe.png"]
    try p.run(); p.waitUntilExit()
    print("screencapture status:", p.terminationStatus, "bytes:", (try? Data(contentsOf: URL(fileURLWithPath: "probe.png")))?.count ?? 0)
} else {
    print("no window found for pid")
}
kill(pid, SIGTERM)
