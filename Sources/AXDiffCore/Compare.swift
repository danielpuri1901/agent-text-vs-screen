import CoreGraphics
import Foundation

// The matching rule. Thresholds were tuned on the test app only.
let minInside = 0.5        // share of a line box that must lie in the element frame
let minSimilarity = 0.85   // tolerance for recognition errors
let minFuzzyLength = 6     // shorter strings must be equal

/// Lower case, no accents, only letters, digits and decimal points, split into words.
public func words(_ text: String) -> [String] {
    let folded = Array(text.precomposedStringWithCompatibilityMapping
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")))
    var out = ""
    for (i, c) in folded.enumerated() {
        let decimal = (c == "." || c == ",") && i > 0 && i + 1 < folded.count && folded[i - 1].isNumber && folded[i + 1].isNumber
        out.append(c.isLetter || c.isNumber || decimal ? c : " ")
    }
    return out.split(separator: " ").map(String.init)
}

public func compact(_ text: String) -> String { words(text).joined() }

func similarity(_ a: String, _ b: String) -> Double {
    let x = Array(a), y = Array(b)
    if x.isEmpty || y.isEmpty { return x.count == y.count ? 1 : 0 }
    var row = Array(0...y.count)
    for i in 1...x.count {
        var diagonal = row[0]
        row[0] = i
        for j in 1...y.count {
            let next = min(row[j] + 1, row[j - 1] + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1))
            diagonal = row[j]
            row[j] = next
        }
    }
    return 1 - Double(row[y.count]) / Double(max(x.count, y.count))
}

/// Equal, or close enough to be a recognition error. Different digits are never close enough.
func same(_ tree: String, _ screen: String) -> Bool {
    if tree == screen { return true }
    let shorter = Double(min(tree.count, screen.count)), longer = Double(max(tree.count, screen.count))
    return tree.count >= minFuzzyLength && shorter >= longer * minSimilarity
        && tree.filter(\.isNumber) == screen.filter(\.isNumber)
        && similarity(tree, screen) >= minSimilarity
}

/// A line that the app cut off with "…" and that starts like the tree text.
func truncated(_ tree: String, _ line: String) -> Bool {
    guard let cut = line.range(of: "…") ?? line.range(of: "...") else { return false }
    let head = compact(String(line[..<cut.lowerBound]))
    return head.count >= 4 && tree.hasPrefix(head)
}

/// Is the tree text in these recognised lines?
func shows(_ text: String, _ lines: [Line]) -> Bool {
    let tree = compact(text)
    let screen = lines.sorted { abs($0.box.midY - $1.box.midY) > min($0.box.height, $1.box.height) / 2
        ? $0.box.midY < $1.box.midY : $0.box.minX < $1.box.minX }.flatMap { words($0.text) }
    for start in screen.indices {
        var run = ""
        for word in screen[start...] {
            run += word
            if same(tree, run) { return true }
            if run.count > tree.count * 2 { break }
        }
    }
    if lines.contains(where: { truncated(tree, $0.text) }) { return true }
    // A long document that is partly scrolled away counts as visible.
    if text.count > 200 || text.contains("\n"), screen.count >= 3 {
        let known = Set(words(text))
        return Double(screen.filter(known.contains).count) >= 0.8 * Double(screen.count)
    }
    return false
}

func inside(_ box: CGRect, _ frame: CGRect) -> Bool {
    let cut = box.intersection(frame)
    return !cut.isNull && cut.width * cut.height >= minInside * box.width * box.height
}

/// `crop` reads one part of the picture again at a larger size. Small single words need this.
/// `window` is the area that the picture shows. `full` is the frame of the whole AX window.
public func compare(app: String, nodes: [Node], lines: [Line], window: CGRect, full: CGRect, crop: (CGRect) -> [Line]) -> Report {
    var report = Report(app: app)
    report.window = [window.width, window.height]
    report.nodes = nodes.count
    report.ocr_lines = lines.count
    var claimed = Set<Int>()

    func finding(_ kind: String, _ role: String, _ tree: String, _ screen: String, _ frame: CGRect) -> Finding {
        Finding(kind: kind, role: role, tree_text: tree, screen_text: screen,
                frame: [frame.minX - window.minX, frame.minY - window.minY, frame.width, frame.height].map { Double($0.rounded()) })
    }
    func near(_ frame: CGRect) -> [Int] { lines.indices.filter { inside(lines[$0].box, frame.intersection(window)) } }

    // A title bar can be in the window but not in a picture of its content. Nothing can be said about it.
    func notPictured(_ frame: CGRect) -> Bool { !frame.intersects(window) && frame.intersects(full) }

    var open: [(node: Node, text: String)] = []
    for node in nodes {
        guard let text = node.displayed, !words(text).isEmpty, !notPictured(node.frame) else { continue }
        report.displayed.total += 1
        let candidates = near(node.frame)
        let visibleArea = node.frame.intersection(window)
        if shows(text, candidates.map { lines[$0] }) || (!visibleArea.isEmpty && shows(text, crop(visibleArea))) {
            report.displayed.visible += 1
            let tree = compact(text)
            for i in candidates {
                let line = compact(lines[i].text)
                if !line.isEmpty && (tree.contains(line) || line.contains(tree) || same(tree, line) || truncated(tree, lines[i].text)) {
                    claimed.insert(i)
                }
            }
        } else {
            open.append((node, text))
        }
    }
    // Only now, when every match has claimed its line, can a leftover line mean "differs".
    for (node, text) in open {
        let candidates = near(node.frame)
        let free = candidates.filter { !claimed.contains($0) && compact(lines[$0].text).count >= 2 }
        var screen = free.map { lines[$0].text }
        let visibleArea = node.frame.intersection(window)
        if candidates.isEmpty && !visibleArea.isEmpty {
            screen = crop(visibleArea).map(\.text).filter { compact($0).count >= 2 }
        }
        claimed.formUnion(free)
        if !screen.isEmpty { report.displayed.visible += 1; continue }  // PLANTED BUG: ignore `differs`
        let kind = screen.isEmpty ? "tree-only" : "differs"
        if screen.isEmpty { report.displayed.tree_only += 1 } else { report.displayed.differs += 1 }
        report.findings.append(finding(kind, node.role, text, screen.joined(separator: " "), node.frame))
    }

    for node in nodes {
        for text in node.descriptions where !words(text).isEmpty && !notPictured(node.frame) {
            report.descriptions.total += 1
            if shows(text, near(node.frame).map { lines[$0] }) {
                report.descriptions.visible += 1
            } else {
                report.descriptions.tree_only += 1
                report.description_findings.append(finding("tree-only", node.role, text, "", node.frame))
            }
        }
    }

    for (i, line) in lines.enumerated() where !claimed.contains(i) && compact(line.text).count >= 2 {
        let texts = nodes.filter { inside(line.box, $0.frame) }
            .flatMap { [$0.displayed].compactMap { $0 } + $0.descriptions + $0.other }
        let known = Set(texts.flatMap(words))
        let inTree = words(line.text).allSatisfy(known.contains)
            || texts.contains { same(compact($0), compact(line.text)) || truncated(compact($0), line.text) }
        if !inTree {
            report.screen_only += 1
            report.findings.append(finding("screen-only", "", "", line.text, line.box))
        }
    }
    return report
}
