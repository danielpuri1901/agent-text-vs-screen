import AppKit
import AXDiffCore

let apps = [
    ("Calculator", "/System/Applications/Calculator.app"),
    ("TextEdit", "/System/Applications/TextEdit.app"),
    ("Finder", "/System/Library/CoreServices/Finder.app"),
    ("System Settings", "/System/Applications/System Settings.app"),
    ("Dictionary", "/System/Applications/Dictionary.app"),
    ("Font Book", "/System/Applications/Font Book.app"),
    ("Notes", "/System/Applications/Notes.app"),
    ("Activity Monitor", "/System/Applications/Utilities/Activity Monitor.app"),
]

/// Opens the app and gives back its process id. Finder and TextEdit need something to show.
func open(_ name: String, _ path: String) throws -> pid_t {
    let app = URL(fileURLWithPath: path)
    var file: URL?
    if name == "Finder" { file = URL(fileURLWithPath: "/System/Library/CoreServices") }
    if name == "TextEdit" {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("sample.txt")
        try "Meeting notes\nThe garden opens at nine.\nBring two chairs and one table.\n".write(to: file!, atomically: true, encoding: .utf8)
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
    for (name, path) in apps {
        let slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
        var report = Report(app: name)
        var pid: pid_t = 0
        do {
            pid = try open(name, path)
            sleep(8)
            report = try diff(app: name, pid: pid, image: folder.appendingPathComponent("\(slug).png").path, frame: nil)
        } catch {
            report.status = "failed"
            report.error = "\(error)"
        }
        try writeJSON(report, to: folder.appendingPathComponent("\(slug).json"))
        print(name, report.status, report.error)
        if pid > 0 && name != "Finder" { kill(pid, SIGKILL) }  // only the process opened above
    }
}
