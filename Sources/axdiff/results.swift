import AppKit
import AXDiffCore
import TabularData

func reports(_ results: URL) throws -> [Report] {
    let folder = results.appendingPathComponent("apps")
    return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }.sorted()
        .map { try readJSON(Report.self, from: folder.appendingPathComponent($0)) }
}

struct AppSummary: Codable {
    var app, group, status: String
    var displayed_total, visible, in_view_but_not_visible, scrolled_away, changed_while_reading, unreadable: Int
    var in_view_but_not_visible_percent, scrolled_away_percent, both_percent, not_judged_percent: Double?
    var findings: [String: Int]
    var unreadable_lines, descriptions_total, descriptions_not_visible: Int
}

struct Summary: Codable {
    var baseline_percent_android_nodes_clay: Double
    var apps, groups: [AppSummary]
}

func percent(_ part: Int, _ total: Int) -> Double? {
    total == 0 ? nil : (Double(part) / Double(total) * 1000).rounded() / 10
}

func row(_ name: String, _ status: String, _ list: [Report]) -> AppSummary {
    func sum(_ value: (Report) -> Int) -> Int { list.reduce(0) { $0 + value($1) } }
    let total = sum { $0.displayed.total }, hidden = sum { $0.displayed.tree_only + $0.displayed.differs }
    let scrolled = sum { $0.displayed.scrolled_away }, changed = sum { $0.displayed.changed }, unreadable = sum { $0.displayed.unreadable }
    return AppSummary(app: name, group: list.first?.group ?? "", status: status, displayed_total: total, visible: sum { $0.displayed.visible },
                      in_view_but_not_visible: hidden, scrolled_away: scrolled, changed_while_reading: changed, unreadable: unreadable,
                      in_view_but_not_visible_percent: percent(hidden, total), scrolled_away_percent: percent(scrolled, total),
                      both_percent: percent(hidden + scrolled, total), not_judged_percent: percent(changed + unreadable, total),
                      findings: Dictionary(grouping: list.flatMap(\.findings), by: \.kind).mapValues(\.count),
                      unreadable_lines: sum { $0.unreadable_lines }, descriptions_total: sum { $0.descriptions.total },
                      descriptions_not_visible: sum { $0.descriptions.tree_only })
}

func summary(_ results: URL) throws {
    let list = try reports(results)
    let groups = Dictionary(grouping: list.filter { $0.status == "ok" }, by: \.group)
    let out = Summary(baseline_percent_android_nodes_clay: 10.6, apps: list.map { row($0.app, $0.status, [$0]) },
                      groups: groups.keys.sorted().map { row("all \($0) apps", "ok", groups[$0]!) })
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
                  ("misread words", "is a recognition error"), ("scrolled row over another panel", "panel below the table"),
                  ("frame of size zero", "frame of size zero"), ("wrapped file names", "wrapped name")]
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
    for report in try reports(results) where report.group == "held-out" {
        for finding in report.findings { groups["\(report.app)|\(finding.kind)", default: []].append((report, finding)) }
    }
    var queues = groups.keys.sorted().map { groups[$0]!.shuffled(using: &random) }
    var sample: [(Report, Finding)] = []
    // Take one from each app and kind in turn until there are 100 or nothing is left. At most 25 come from one app.
    func open(_ i: Int) -> Bool { queues[i].last.map { next in sample.filter { $0.0.app == next.0.app }.count < 25 } ?? false }
    while sample.count < 100 && queues.indices.contains(where: open) {
        for i in queues.indices where open(i) && sample.count < 100 { sample.append(queues[i].removeLast()) }
    }

    func cell(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    var csv = "id,app,kind,tree_text,screen_text,near,verdict,note\n"
    for (i, (report, finding)) in sample.enumerated() {
        csv += "\(i + 1),\(cell(report.app)),\(finding.kind),\(cell(finding.tree_text)),\(cell(finding.screen_text)),\(cell(finding.near.joined(separator: "\n"))),,\n"
    }
    try csv.write(to: results.appendingPathComponent("handcheck.csv"), atomically: true, encoding: .utf8)

    let sheets = results.appendingPathComponent("sheets")
    try? FileManager.default.removeItem(at: sheets)
    try FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
    for start in stride(from: 0, to: sample.count, by: 6) {
        try drawSheet(Array(sample[start..<min(start + 6, sample.count)]), first: start + 1, results: results,
                      to: sheets.appendingPathComponent(String(format: "sheet-%02d.png", start / 6 + 1)))
    }
    print("\(sample.count) of \(groups.values.reduce(0) { $0 + $1.count }) findings sampled")
}

/// One row per finding: the element with its surroundings, the whole window, then the texts.
/// Red is the element or line. Blue is the visible part of the scroll areas around it. Grey is outside the picture.
func drawSheet(_ rows: [(Report, Finding)], first: Int, results: URL, to url: URL) throws {
    let width = 1700.0, rowHeight = 320.0, height = rowHeight * Double(rows.count)
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height),
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw Failure("cannot make a bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    func rect(_ f: [Double]) -> CGRect { CGRect(x: f[0], y: f[1], width: f[2], height: f[3]) }
    for (n, (report, finding)) in rows.enumerated() {
        let top = height - rowHeight * Double(n)
        let picture = try loadImage(results.appendingPathComponent("apps/\(report.image)").path)
        let window = CGRect(x: 0, y: 0, width: report.window[0], height: report.window[1]), frame = rect(finding.frame)
        /// Draws `part` (window points, y down) into a box of the sheet.
        func show(_ part: CGRect, x: Double, width: Double) {
            let zoom = min(width / part.width, (rowHeight - 10) / part.height)
            func place(_ r: CGRect) -> CGRect {
                CGRect(x: x + (r.minX - part.minX) * zoom, y: top - 5 - (r.maxY - part.minY) * zoom, width: r.width * zoom, height: r.height * zoom)
            }
            context.cgContext.saveGState()
            context.cgContext.clip(to: place(part))
            NSColor.lightGray.setFill()
            place(part).fill()
            context.cgContext.draw(picture, in: place(window))
            for (box, color) in [(finding.scroll_area.map(rect), NSColor.blue), (frame, .red)] {
                guard let box else { continue }
                color.setStroke()
                let line = NSBezierPath(rect: place(box))
                line.lineWidth = 2
                line.stroke()
            }
            context.cgContext.restoreGState()
        }
        let grow = CGSize(width: max(40, (320 - frame.width) / 2), height: max(30, (150 - frame.height) / 2))
        show(frame.insetBy(dx: -grow.width, dy: -grow.height), x: 5, width: 640)
        // The whole window, and up to half a window more on each side when the frame is outside.
        show(window.union(frame).intersection(window.insetBy(dx: -window.width / 2, dy: -window.height / 2)), x: 655, width: 440)
        let text = """
        id \(first + n)   \(report.app)   \(finding.kind)   \(finding.role)
        tree: \(finding.tree_text.prefix(200))
        screen: \(finding.screen_text.prefix(200))
        frame x, y, width, height: \(finding.frame.map { String(Int($0)) }.joined(separator: ", "))\(frame.intersects(window) ? "" : " (outside the window)")
        tree texts at this place:
        \(finding.near.map { String($0.prefix(90)) }.joined(separator: "\n"))
        """
        text.draw(in: NSRect(x: 1105, y: top - rowHeight + 5, width: width - 1110, height: rowHeight - 10),
                  withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black])
        NSColor.gray.setFill()
        NSRect(x: 0, y: top - rowHeight, width: width, height: 1).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
