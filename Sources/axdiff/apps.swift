import AppKit
import AXDiffCore

/// Version 1 never ran on these. The hand check of version 2 uses only them.
let heldOut = ["Utilities/System Information", "Utilities/Disk Utility", "Calendar", "Contacts", "Reminders", "Utilities/Script Editor",
               "Utilities/Audio MIDI Setup", "Stickies", "Automator", "Chess", "Utilities/Console", "Utilities/ColorSync Utility"]
/// The fixes of version 2 were designed after we saw these, so they are reported apart.
let old = ["Calculator", "TextEdit", "Finder", "System Settings", "Dictionary", "Font Book", "Notes", "Utilities/Activity Monitor"]

/// Opens the app and gives back its process id. Finder, TextEdit and Script Editor need something to show.
func open(_ name: String, _ path: String) throws -> pid_t {
    let app = URL(fileURLWithPath: path)
    var file: URL?
    if name == "Finder" { file = URL(fileURLWithPath: "/System/Library/CoreServices") }
    if name == "TextEdit" {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("sample.txt")
        try "Meeting notes\nThe garden opens at nine.\nBring two chairs and one table.\n".write(to: file!, atomically: true, encoding: .utf8)
    }
    if name == "Script Editor" {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("sample.applescript")
        try "-- Adds two numbers\nset total to 2 + 3\nreturn total\n".write(to: file!, atomically: true, encoding: .utf8)
    }
    let done = DispatchSemaphore(value: 0)
    var pid: pid_t = 0
    var failure = ""
    let finish: (NSRunningApplication?, Error?) -> Void = { running, error in
        pid = running?.processIdentifier ?? 0
        failure = error?.localizedDescription ?? ""
        done.signal()
    }
    if let file {
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init(), completionHandler: finish)
    } else {
        NSWorkspace.shared.openApplication(at: app, configuration: .init(), completionHandler: finish)
    }
    guard done.wait(timeout: .now() + 30) == .success, pid > 0 else { throw Failure("did not open: \(failure)") }
    return pid
}

func runApps(_ results: URL) throws {
    // This opens real apps and reads them, so it must never run on a personal Mac.
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else {
        throw Failure("`apps` runs only on a GitHub Actions runner.")
    }
    let folder = results.appendingPathComponent("apps")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (group, item) in heldOut.map({ ("held-out", $0) }) + old.map({ ("old", $0) }) {
        let name = URL(fileURLWithPath: item).lastPathComponent
        let path = name == "Finder" ? "/System/Library/CoreServices/Finder.app" : "/System/Applications/\(item).app"
        let slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
        var report = Report(app: name)
        var pid: pid_t = 0
        do {
            pid = try open(name, path)
            // Some apps need longer for their first window.
            for attempt in 1...4 {
                sleep(8)
                do {
                    report = try diff(app: name, pid: pid, image: folder.appendingPathComponent("\(slug).png").path, frame: nil)
                    break
                } catch where attempt < 4 { continue }
            }
        } catch {
            report.status = "failed"
            report.error = "\(error)".replacingOccurrences(of: "\(pid)", with: "of \(name)")
        }
        report.group = group
        try writeJSON(report, to: folder.appendingPathComponent("\(slug).json"))
        print(name, report.status, report.error)
        if pid > 0 && name != "Finder" { kill(pid, SIGKILL) }  // only the process opened above
    }
}
