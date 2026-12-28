// Starts the test app, runs the comparer on it and compares the findings with the manifest.
// Exit status 1 means that a planted difference was missed.
// usage: check [manifest.json] [output-dir]
import AXDiffCore
import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
let manifest = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "manifest.json")
let out = URL(fileURLWithPath: arguments.count > 2 ? arguments[2] : ".build/check")
try FileManager.default.createDirectory(at: out.appendingPathComponent("apps"), withIntermediateDirectories: true)
let items = try readJSON([Planted].self, from: manifest)
let png = out.appendingPathComponent("apps/testapp.png").path

let app = Process()
app.executableURL = URL(fileURLWithPath: arguments[0]).deletingLastPathComponent().appendingPathComponent("testapp")
app.arguments = [manifest.path, png]
let pipe = Pipe(), commands = Pipe()
app.standardOutput = pipe
app.standardInput = commands
try app.run()

func stop(_ message: String) -> Never {
    print(message)
    app.terminate()
    exit(1)
}

func readLine() -> String {
    var output = ""
    while !output.hasSuffix("\n") {
        let data = pipe.fileHandleForReading.availableData
        if data.isEmpty { break }
        output += String(decoding: data, as: UTF8.self)
    }
    return output
}
let f = readLine().replacingOccurrences(of: "ready ", with: "").split(whereSeparator: { ",\n".contains($0) }).compactMap { Double($0) }
guard f.count == 4 else { stop("test app did not start") }

// On a machine with screen capture permission (the CI runner) use a real window picture.
let real = CGPreflightScreenCaptureAccess()
var report: Report
do {
    report = try diff(app: "testapp", pid: app.processIdentifier,
                      image: real ? out.appendingPathComponent("apps/testapp-window.png").path : png,
                      frame: real ? nil : CGRect(x: f[0], y: f[1], width: f[2], height: f[3])) {
        usleep(400_000)  // a real window capture also takes some time
        commands.fileHandleForWriting.write(Data("draw\n".utf8))
        _ = readLine()
    }
} catch {
    stop("error: \(error)")
}
app.terminate()
app.waitUntilExit()
try writeJSON(report, to: out.appendingPathComponent("apps/testapp.json"))

var left = report.findings
var found: [String: Int] = [:], planted: [String: Int] = [:]
var missed: [Planted] = []
for item in items where !["match", "live"].contains(item.kind) {
    planted[item.kind, default: 0] += 1
    let hit = left.firstIndex {
        $0.kind == item.kind
            && (item.tree.isEmpty || compact($0.tree_text) == compact(item.tree))
            && (item.screen.isEmpty || compact($0.screen_text).contains(compact(item.screen)))
    }
    if let hit {
        left.remove(at: hit)
        found[item.kind, default: 0] += 1
    } else {
        missed.append(item)
    }
}
print("picture: \(real ? "real window capture" : "the test app's own drawing")")
for kind in planted.keys.sorted() { print("\(kind): found \(found[kind] ?? 0) of \(planted[kind]!)") }
print("normal controls: \(items.filter { $0.kind == "match" }.count)")
print("displayed tree texts: \(report.displayed.total), recognised lines: \(report.ocr_lines)")
print("changed while reading: \(report.displayed.changed), unreadable: \(report.displayed.unreadable) texts and \(report.unreadable_lines) lines, attempt used: \(report.attempt)")
for item in missed { print("MISSED \(item.kind) \(item.how): tree \"\(item.tree)\" screen \"\(item.screen)\"") }
for x in left { print("FALSE ALARM \(x.kind) \(x.role): tree \"\(x.tree_text)\" screen \"\(x.screen_text)\"") }
for x in report.unreadable { print("unreadable \(x.role): tree \"\(x.tree_text)\" screen \"\(x.screen_text)\"") }
print("descriptions not drawn: \(report.descriptions.tree_only) of \(report.descriptions.total)")
print("missed: \(missed.count), false alarms: \(left.count)")
exit(missed.isEmpty ? 0 : 1)
