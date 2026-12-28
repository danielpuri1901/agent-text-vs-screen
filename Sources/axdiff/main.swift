import AXDiffCore
import Foundation

let usage = """
axdiff read --pid <pid> --out <report.json> [--image <picture.png> --frame x,y,width,height]
axdiff apps <results-dir>       (GitHub Actions runner only)
axdiff summary <results-dir>
axdiff handcheck <results-dir>   (never overwrites an existing handcheck.csv)
axdiff verdicts <results-dir>
"""

func option(_ name: String) -> String? {
    let a = CommandLine.arguments
    return a.firstIndex(of: name).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil }
}

func run() throws {
    let a = CommandLine.arguments
    guard a.count > 2 else { throw Failure(usage) }
    switch a[1] {
    case "read":
        guard let pid = option("--pid").flatMap(Int32.init), let out = option("--out") else { throw Failure(usage) }
        let url = URL(fileURLWithPath: out)
        var image = url.deletingPathExtension().appendingPathExtension("png").path
        var frame: CGRect?
        if let given = option("--image") {
            let f = (option("--frame") ?? "").split(separator: ",").compactMap { Double($0) }
            guard f.count == 4 else { throw Failure("--image needs --frame x,y,width,height") }
            (image, frame) = (given, CGRect(x: f[0], y: f[1], width: f[2], height: f[3]))
        }
        try writeJSON(diff(app: "pid \(pid)", pid: pid, image: image, frame: frame), to: url)
    case "apps": try runApps(URL(fileURLWithPath: a[2]))
    case "summary": try summary(URL(fileURLWithPath: a[2]))
    case "handcheck": try handcheck(URL(fileURLWithPath: a[2]))
    case "verdicts": try countVerdicts(URL(fileURLWithPath: a[2]))
    default: throw Failure(usage)
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
