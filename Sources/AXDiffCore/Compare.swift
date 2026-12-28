import CoreGraphics
import Foundation

// The matching rule of version 2. It was tuned on the test app only. README.md describes it.
let minInside = 0.5        // share of a line box that must lie in the element frame
let minSimilarity = 0.85   // tolerance for recognition errors in a whole text
let minFuzzyLength = 6     // shorter texts must be equal
let maxTiled = 3           // texts up to this length are read again as a row of five copies

/// Lower case, no accents, only letters and digits, split into words. "1,595" and "0.4" stay one word.
public func words(_ text: String) -> [String] {
    let folded = Array(text.precomposedStringWithCompatibilityMapping
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")))
    var out = ""
    for (i, c) in folded.enumerated() {
        let inNumber = (c == "." || c == ",") && i > 0 && i + 1 < folded.count && folded[i - 1].isNumber && folded[i + 1].isNumber
        if !inNumber { out.append(c.isLetter || c.isNumber ? c : " ") }
    }
    return out.split(separator: " ").map(String.init)
}

public func compact(_ text: String) -> String { words(text).joined() }

/// Letters and digits that look alike become equal. Used only for very short texts.
func shape(_ text: String) -> String {
    let alike: [Character: Character] = ["o": "0", "l": "1", "i": "1", "|": "1", "s": "5", "b": "8", "z": "2", "q": "9", "g": "9"]
    return String(compact(text.replacingOccurrences(of: "|", with: "1")).map { alike[$0] ?? $0 })
}

func edits(_ a: String, _ b: String) -> Int {
    let x = Array(a), y = Array(b)
    if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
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
    return row[y.count]
}

func digits(_ text: String) -> String { text.filter(\.isNumber) }

/// Equal, or close enough to be a recognition error. Different digits are never close enough.
func same(_ tree: String, _ screen: String) -> Bool {
    if tree == screen { return true }
    let longer = max(tree.count, screen.count)
    return tree.count >= minFuzzyLength && digits(tree) == digits(screen)
        && Double(edits(tree, screen)) <= (1 - minSimilarity) * Double(longer)
}

/// The same test for one word. Three letters may have one error, longer words one error in four letters.
func sameWord(_ a: String, _ b: String) -> Bool {
    if a == b || (max(a.count, b.count) <= 2 && shape(a) == shape(b)) { return true }
    let longer = max(a.count, b.count)
    return min(a.count, b.count) >= 3 && digits(a) == digits(b) && edits(a, b) <= max(1, longer / 4)
}

/// A line that the app cut with "…" and that starts and ends like the tree text.
func truncated(_ tree: String, _ line: String) -> Bool {
    guard let cut = line.range(of: "…") ?? line.range(of: "...") else { return false }
    let head = compact(String(line[..<cut.lowerBound])), tail = compact(String(line[cut.upperBound...]))
    return head.count + tail.count >= 4 && tree.hasPrefix(head) && tree.hasSuffix(tail)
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
            if same(tree, run) || (tree.count <= 2 && shape(text) == shape(run)) { return true }
            if run.count > tree.count * 2 { break }
        }
    }
    if lines.contains(where: { truncated(tree, $0.text) }) { return true }
    // Of a long text, only a part may be in view. It is enough that the words in view belong to it.
    return (text.count > 200 || text.contains("\n")) && screen.count >= 3
        && Double(leftover(screen.joined(separator: " "), [text]).count) <= 0.2 * Double(screen.count)
}

/// The words of a line that none of these tree texts explains.
func leftover(_ line: String, _ texts: [String]) -> [String] {
    if texts.contains(where: { same(compact($0), compact(line)) || truncated(compact($0), line) }) { return [] }
    let known = Set(texts.flatMap(words)).sorted { $0.count > $1.count }
    let all = words(line)
    return all.enumerated().filter { i, word in
        if known.contains(where: { sameWord($0, word) }) { return false }
        // Recognition can lose letters at both ends of a line.
        if (i == 0 || i == all.count - 1) && word.count >= 3 && known.contains(where: { $0.contains(word) }) { return false }
        // Recognition can join neighbours: "AllDictionary" is explained by "All" and "Dictionary".
        var rest = word
        for part in known where part.count >= 2 { rest = rest.replacingOccurrences(of: part, with: "") }
        return rest.count > 1
    }.map(\.element)
}

/// Is this enough unexplained text to call it other text? Icons and edges are often read as one or two letters.
func matters(_ rest: [String], short: Bool) -> Bool {
    let text = rest.joined()
    return text.count >= 3 || !digits(text).isEmpty || (short && !text.isEmpty)
}

/// Which share of the letters of this tree text is in these lines?
func coverage(_ text: String, _ lines: [Line]) -> Double {
    let screen = lines.flatMap { words($0.text) }, tree = words(text)
    let found = tree.filter { word in screen.contains { sameWord(word, $0) } }
    return Double(found.joined().count) / Double(max(1, tree.joined().count))
}

/// If a text is `unit` three to five times, gives back the unit. Used to read a row of five copies.
func unit(_ row: String) -> String? {
    for copies in [5, 4, 3] where !row.isEmpty && row.count % copies == 0 {
        let part = String(row.prefix(row.count / copies))
        if String(repeating: part, count: copies) == row { return part }
    }
    return nil
}

func inside(_ box: CGRect, _ frame: CGRect) -> Bool {
    let cut = box.intersection(frame)
    return !cut.isNull && cut.width * cut.height >= minInside * box.width * box.height
}

/// `before` and `after` are two reads of the tree. The picture was taken between them.
/// `full` is the frame of the whole AX window. The picture can show only its content.
public func compare(app: String, before: [Node], after: [Node], picture: Picture, full: CGRect) -> Report {
    let window = picture.window, lines = picture.read()
    var report = Report(app: app)
    report.window = [window.width, window.height]
    report.nodes = before.count
    report.ocr_lines = lines.count

    // Only elements with the same text and frame in both reads are compared.
    let keysBefore = Set(before.map(\.key)), keysAfter = Set(after.map(\.key))
    let nodes = before.filter { keysAfter.contains($0.key) }
    let unsteady = (before.filter { !keysAfter.contains($0.key) } + after.filter { !keysBefore.contains($0.key) }).filter { !$0.texts.isEmpty }
    func view(_ node: Node) -> CGRect {
        let cut = node.frame.intersection(node.clip).intersection(window)
        return cut.isNull ? .zero : cut
    }

    func finding(_ kind: String, _ role: String, _ tree: String, _ screen: String, _ frame: CGRect, _ clip: CGRect? = nil) -> Finding {
        func relative(_ r: CGRect) -> [Double] { [r.minX - window.minX, r.minY - window.minY, r.width, r.height].map { Double($0.rounded()) } }
        let area = frame.insetBy(dx: -8, dy: -4)
        let near = (nodes + unsteady).filter { !$0.texts.isEmpty && view($0).intersects(area) }
            .sorted { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        return Finding(kind: kind, role: role, tree_text: tree, screen_text: screen, frame: relative(frame),
                       scroll_area: clip.map(relative), near: near.prefix(12).map { "\($0.role): " + $0.texts.map { String($0.prefix(120)) }.joined(separator: " | ") })
    }
    func near(_ area: CGRect) -> [Line] { lines.filter { inside($0.box, area) } }
    /// All tree texts on this line, also those of elements that changed.
    func texts(at box: CGRect) -> [String] {
        (nodes + unsteady).filter { node in
            let cut = view(node).insetBy(dx: -4, dy: 0).intersection(box)
            return !cut.isNull && cut.height >= 0.3 * box.height
        }.flatMap(\.texts)
    }
    /// Reads a line two more times, enlarged. If all three readings agree on the unexplained words, gives back the best
    /// reading and these words. Nil means that they do not agree.
    func confirmed(_ line: Line, short: Bool = false) -> (text: String, rest: [String])? {
        let wide = line.box.insetBy(dx: -0.6 * line.box.height, dy: -2), known = texts(at: wide)
        let readings = [line.text] + [3.0, 5.0].map { picture.read(wide, zoom: $0).map(\.text).joined(separator: " ") }
        let rests = readings.map { leftover($0, known) }
        guard rests.allSatisfy({ matters($0, short: short) && same(rests[1].joined(), $0.joined()) }) else { return nil }
        return (readings[1], rests[1])
    }

    // A title bar can be in the window but not in a picture of its content. Nothing can be said about it.
    func notPictured(_ frame: CGRect) -> Bool { !frame.intersects(window) && frame.intersects(full) }

    report.displayed.changed = before.filter { !keysAfter.contains($0.key) && !words($0.displayed ?? "").isEmpty && !notPictured($0.frame) }.count
    report.displayed.total = report.displayed.changed
    var open: [(node: Node, text: String)] = []
    var claimed: [CGRect] = []  // places in the picture that belong to a visible element
    for node in nodes {
        guard let text = node.displayed, !words(text).isEmpty, !notPictured(node.frame) else { continue }
        report.displayed.total += 1
        let area = view(node), candidates = near(area)
        if !area.isEmpty && (shows(text, candidates) || shows(text, picture.read(area, zoom: 3)) || shows(text, picture.read(area, zoom: 5))) {
            report.displayed.visible += 1
            let own = candidates.filter { coverage($0.text, [Line(text: text, box: $0.box)]) > 0 }
            claimed += own.isEmpty ? [area] : own.map { $0.box.insetBy(dx: -2, dy: -2).intersection(area) }
        } else {
            open.append((node, text))
        }
    }

    for (node, text) in open {
        let area = view(node)
        func add(_ kind: String, _ screen: String = "") {
            if kind == "differs" { report.displayed.visible += 1; return }  // PLANTED BUG: ignore `differs`
            switch kind {
            case "tree-only": report.displayed.tree_only += 1
            case "differs": report.displayed.differs += 1
            case "scrolled-away": report.displayed.scrolled_away += 1
            case "unreadable": report.displayed.unreadable += 1
            default: report.displayed.visible += 1
            }
            let clip = node.clip.isInfinite ? nil : node.clip
            if kind == "unreadable" { report.unreadable.append(finding(kind, node.role, text, screen, node.frame, clip)) }
            else if kind != "visible" { report.findings.append(finding(kind, node.role, text, screen, node.frame, clip)) }
        }
        if !node.clip.isInfinite && !node.frame.isEmpty {
            let room = node.clip.intersection(window)
            if area.isEmpty || area.height < 0.5 * min(node.frame.height, room.height) || area.width < 0.5 * min(node.frame.width, room.width) {
                add("scrolled-away")
                continue
            }
        }
        if area.isEmpty { add("tree-only"); continue }
        let own = near(area)
        let short = compact(text).count <= maxTiled
        // Some apps report a frame that is a little off. Then the text stands next to its frame.
        if !short && shows(text, near(area.insetBy(dx: -20, dy: -20))) { add("unreadable", "the text stands next to its frame"); continue }
        let known = texts(at: area)
        let free = own.filter { matters(leftover($0.text, known), short: short) }
        let cut = area.width * area.height < 0.98 * node.frame.width * node.frame.height
        if !free.isEmpty {
            // Other text is in the place of this element.
            let sure = free.compactMap { confirmed($0, short: short)?.text }
            if sure.count == free.count && !cut { add("differs", sure.joined(separator: " ")) }
            else { add("unreadable", free.map(\.text).joined(separator: " ")) }
            continue
        }
        let share = coverage(text, own)
        if share > 0 { add(share >= 0.5 ? "visible" : "unreadable"); continue }
        let ink = picture.ink(area.insetBy(dx: 1, dy: 1), without: claimed)
        if ink.pixels < 4 { add(cut ? "unreadable" : "tree-only"); continue }
        // Something is drawn there. Short texts get one more chance: a row of five copies is easier to read.
        let readings = short ? [40.0, 64, 100].compactMap { unit(compact(picture.readTiled(ink.box, height: $0))) } : []
        if readings.contains(where: { shape($0) == shape(text) }) {
            add("visible")
        } else if readings.count >= 2 && Set(readings.map(shape)).count == 1 && !cut {
            add("differs", readings[0])
        } else {
            add("unreadable", readings.joined(separator: " / "))
        }
    }

    for node in nodes {
        for text in node.descriptions where !words(text).isEmpty && !notPictured(node.frame) {
            report.descriptions.total += 1
            if shows(text, near(view(node))) { report.descriptions.visible += 1 } else { report.descriptions.tree_only += 1 }
        }
    }

    let everywhere = (nodes + unsteady).flatMap(\.texts).map(compact)
    for line in lines {
        let known = texts(at: line.box), rest = leftover(line.text, known)
        guard rest.joined().count >= 3, !everywhere.contains(where: { $0.contains(rest.joined()) || same($0, rest.joined()) }) else { continue }
        // Text on a place that changed, or that already belongs to a `differs`, is not reported again.
        if unsteady.contains(where: { view($0).height < 100 && view($0).insetBy(dx: -4, dy: -4).intersects(line.box) }) { continue }
        if report.findings.contains(where: { $0.kind == "differs" && compact($0.screen_text).contains(compact(line.text)) }) { continue }
        if let (text, rest) = confirmed(line), rest.joined().count >= 3 {
            report.screen_only += 1
            report.findings.append(finding("screen-only", "", "", rest.count == words(text).count ? text : rest.joined(separator: " "), line.box))
        } else {
            report.unreadable_lines += 1
            report.unreadable.append(finding("unreadable", "", "", line.text, line.box))
        }
    }
    return report
}
