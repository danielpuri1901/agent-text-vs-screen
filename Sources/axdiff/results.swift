import AppKit
import AXDiffCore
import TabularData

func reports(_ results: URL) throws -> [Report] {
    let folder = results.appendingPathComponent("apps")
    return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }.sorted()
        .map { try readJSON(Report.self, from: folder.appendingPathComponent($0)) }
}

struct AppSummary: Codable {
    var app, status: String
    var displayed_total, displayed_visible, tree_only, differs, screen_only: Int
    var not_visible_percent: Double?
    var descriptions_total, descriptions_not_visible: Int
    var descriptions_not_visible_percent: Double?
}

struct Summary: Codable {
    var baseline_percent_android_nodes_clay: Double
    var apps: [AppSummary]
    var pooled: AppSummary
    /// Added after the first run, because one app holds most of the texts.
    var pooled_without_activity_monitor: AppSummary
}

func percent(_ part: Int, _ total: Int) -> Double? {
    total == 0 ? nil : (Double(part) / Double(total) * 1000).rounded() / 10
}

func row(_ name: String, _ status: String, _ list: [Report]) -> AppSummary {
    func sum(_ value: (Report) -> Int) -> Int { list.reduce(0) { $0 + value($1) } }
    let total = sum { $0.displayed.total }, treeOnly = sum { $0.displayed.tree_only }, differs = sum { $0.displayed.differs }
    let labels = sum { $0.descriptions.total }, hidden = sum { $0.descriptions.tree_only }
    return AppSummary(app: name, status: status, displayed_total: total, displayed_visible: sum { $0.displayed.visible },
                      tree_only: treeOnly, differs: differs, screen_only: sum { $0.screen_only },
                      not_visible_percent: percent(treeOnly + differs, total),
                      descriptions_total: labels, descriptions_not_visible: hidden,
                      descriptions_not_visible_percent: percent(hidden, labels))
}

func summary(_ results: URL) throws {
    let list = try reports(results)
    let out = Summary(baseline_percent_android_nodes_clay: 10.6,
                      apps: list.map { row($0.app, $0.status, [$0]) },
                      pooled: row("all apps", "ok", list.filter { $0.status == "ok" }),
                      pooled_without_activity_monitor: row("all apps but Activity Monitor", "ok",
                                                           list.filter { $0.status == "ok" && $0.app != "Activity Monitor" }))
    try writeJSON(out, to: results.appendingPathComponent("summary.json"))
}

/// A small seeded generator (SplitMix64), so that the sample is the same every time.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct Verdicts: Codable {
    var checked: Int
    var verdicts: [String: Int]
    /// The causes of the wrong findings, found by words in the notes of the checker.
    var wrong_by_cause: [String: Int]
    /// True for the picture, but caused by the time between the tree read and the picture.
    var right_but_caused_by_delay: Int
}

/// Counts the verdicts in handcheck.csv. It only reads that file.
func countVerdicts(_ results: URL) throws {
    let rows = try DataFrame(contentsOfCSVFile: results.appendingPathComponent("handcheck.csv"),
                             types: ["verdict": .string, "note": .string]).rows
    let checked = rows.compactMap { row in (row["verdict"] as? String).map { ($0, row["note"] as? String ?? "") } }
    let causes = [("single character not read", "missed the single"), ("neighbours joined", "Recognition joined"),
                  ("misread words", "is a recognition error"), ("scrolled row over another panel", "panel below the table")]
    func cause(_ note: String) -> String { causes.first { note.contains($0.1) }?.0 ?? "other" }
    try writeJSON(Verdicts(checked: checked.count,
                           verdicts: Dictionary(grouping: checked, by: \.0).mapValues(\.count),
                           wrong_by_cause: Dictionary(grouping: checked.filter { $0.0 == "wrong" }) { cause($0.1) }.mapValues(\.count),
                           right_but_caused_by_delay: checked.filter { $0.0 == "right" && $0.1.contains("The delay of the tool causes it") }.count),
                  to: results.appendingPathComponent("verdicts.json"))
}

func handcheck(_ results: URL) throws {
    guard !FileManager.default.fileExists(atPath: results.appendingPathComponent("handcheck.csv").path) else {
        throw Failure("handcheck.csv exists and may hold verdicts. It was not changed.")
    }
    var random = Seeded(state: 20261228)
    var groups: [String: [(Report, Finding)]] = [:]
    for report in try reports(results) {
        for finding in report.findings { groups["\(report.app)|\(finding.kind)", default: []].append((report, finding)) }
    }
    var queues = groups.keys.sorted().map { groups[$0]!.shuffled(using: &random) }
    var sample: [(Report, Finding)] = []
    // Take one from each app and kind in turn until there are 100 or nothing is left.
    while sample.count < 100 && queues.contains(where: { !$0.isEmpty }) {
        for i in queues.indices where !queues[i].isEmpty && sample.count < 100 { sample.append(queues[i].removeLast()) }
    }

    func cell(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    var csv = "id,app,kind,tree_text,screen_text,verdict,note\n"
    for (i, (report, finding)) in sample.enumerated() {
        csv += "\(i + 1),\(cell(report.app)),\(finding.kind),\(cell(finding.tree_text)),\(cell(finding.screen_text)),,\n"
    }
    try csv.write(to: results.appendingPathComponent("handcheck.csv"), atomically: true, encoding: .utf8)

    let sheets = results.appendingPathComponent("sheets")
    try? FileManager.default.removeItem(at: sheets)
    try FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
    for start in stride(from: 0, to: sample.count, by: 10) {
        try drawSheet(Array(sample[start..<min(start + 10, sample.count)]), first: start + 1, results: results,
                      to: sheets.appendingPathComponent(String(format: "sheet-%02d.png", start / 10 + 1)))
    }
    print("\(sample.count) of \(groups.values.reduce(0) { $0 + $1.count }) findings sampled")
}

/// One row per finding: a part of the window with the element frame outlined, then the texts.
func drawSheet(_ rows: [(Report, Finding)], first: Int, results: URL, to url: URL) throws {
    let width = 1200.0, rowHeight = 200.0, cropWidth = 640.0
    let height = rowHeight * Double(rows.count)
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height),
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw Failure("cannot make a bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    for (n, (report, finding)) in rows.enumerated() {
        let bottom = height - rowHeight * Double(n + 1)
        let picture = try loadImage(results.appendingPathComponent("apps/\(report.image)").path)
        let scale = Double(picture.width) / report.window[0]
        let f = finding.frame
        // Context around the frame, at least 320 x 100 points, moved back inside the window.
        let w = min(report.window[0], max(320, f[2] + 80)), h = min(report.window[1], max(100, f[3] + 60))
        let x = max(0, min(f[0] + f[2] / 2 - w / 2, report.window[0] - w))
        let y = max(0, min(f[1] + f[3] / 2 - h / 2, report.window[1] - h))
        let zoom = min(cropWidth / w, (rowHeight - 10) / h)
        if let cut = picture.cropping(to: CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)) {
            context.cgContext.draw(cut, in: CGRect(x: 5, y: bottom + rowHeight - 5 - h * zoom, width: w * zoom, height: h * zoom))
        }
        context.cgContext.saveGState()
        context.cgContext.clip(to: CGRect(x: 0, y: bottom, width: cropWidth + 10, height: rowHeight))
        NSColor.red.setStroke()
        let outline = NSBezierPath(rect: NSRect(x: 5 + (f[0] - x) * zoom, y: bottom + rowHeight - 5 - (f[1] - y + f[3]) * zoom,
                                                width: f[2] * zoom, height: f[3] * zoom))
        outline.lineWidth = 2
        outline.stroke()
        context.cgContext.restoreGState()
        let outside = f[0] >= report.window[0] || f[1] >= report.window[1] || f[0] + f[2] <= 0 || f[1] + f[3] <= 0
        let text = """
        id \(first + n)   \(report.app)   \(finding.kind)   \(finding.role)
        tree: \(finding.tree_text.prefix(160))
        screen: \(finding.screen_text.prefix(160))\(outside ? "\n(the frame is outside the window)" : "")
        """
        text.draw(in: NSRect(x: cropWidth + 20, y: bottom + 5, width: width - cropWidth - 30, height: rowHeight - 15),
                  withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
        NSColor.gray.setFill()
        NSRect(x: 0, y: bottom, width: width, height: 1).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
