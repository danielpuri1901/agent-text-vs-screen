import AppKit
import ApplicationServices
import Vision

public struct Failure: Error, CustomStringConvertible {
    public let description: String
    public init(_ text: String) { description = text }
}

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

private func string(_ element: AXUIElement, _ name: String) -> String? {
    guard let text = attribute(element, name) as? String, !text.isEmpty else { return nil }
    return text
}

private func frame(_ element: AXUIElement) -> CGRect {
    var origin = CGPoint.zero, size = CGSize.zero
    if let v = attribute(element, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &origin) }
    if let v = attribute(element, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &size) }
    return CGRect(origin: origin, size: size)
}

private let textRoles: Set = ["AXStaticText", "AXTextField", "AXTextArea", "AXComboBox"]
private let controlRoles: Set = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXLink", "AXDisclosureTriangle"]
private let menuRoles: Set = ["AXMenuBar", "AXMenuBarItem", "AXMenu"]

/// Reads the largest window of one process. It never looks at any other process.
func readWindow(pid: pid_t) throws -> (nodes: [Node], frame: CGRect) {
    guard AXIsProcessTrusted() else { throw Failure("No accessibility permission for this process.") }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    let windows = (attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { string($0, kAXRoleAttribute) == kAXWindowRole }
    guard let window = windows.max(by: { frame($0).width * frame($0).height < frame($1).width * frame($1).height }) else {
        throw Failure("Process \(pid) has no accessibility window.")
    }
    if [kAXDialogSubrole, kAXSystemDialogSubrole].contains(string(window, kAXSubroleAttribute)) { throw Failure("The window is a dialog.") }
    var nodes: [Node] = []
    var seen = Set<AXUIElement>()
    func walk(_ element: AXUIElement, depth: Int, clip: CGRect) throws {
        guard depth < 40, nodes.count < 5000, seen.insert(element).inserted else { return }
        let role = string(element, kAXRoleAttribute) ?? ""
        // The picture shows one window. A sheet or popover is another window.
        if role == "AXSheet" { throw Failure("The window shows a dialog.") }
        if menuRoles.contains(role) || role == "AXPopover" || string(element, kAXSubroleAttribute) == "AXSecureTextField" { return }
        let value = string(element, kAXValueAttribute), title = string(element, kAXTitleAttribute)
        var node = Node(role: role, frame: frame(element))
        node.clip = clip
        if textRoles.contains(role) { node.displayed = value }
        if controlRoles.contains(role) { node.displayed = title }
        for name in [kAXDescriptionAttribute, kAXHelpAttribute] {
            if let text = string(element, name), !node.descriptions.contains(text) { node.descriptions.append(text) }
        }
        node.other = [value, title, string(element, "AXPlaceholderValue")].compactMap { $0 }.filter { $0 != node.displayed }
        if let date = attribute(element, kAXValueAttribute) as? Date {  // a date picker holds a date, not a string
            let format = DateFormatter()
            format.dateFormat = "M MM d dd y yy MMM MMMM EEE EEEE h hh H HH mm ss a"
            node.other.append(format.string(from: date))
        }
        nodes.append(node)
        let inner = role == kAXScrollAreaRole ? clip.intersection(node.frame) : clip
        // Rows can also scroll away under the header of their table.
        let header = attribute(element, kAXHeaderAttribute).map { frame($0 as! AXUIElement) }
        for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            var room = inner
            if let header, !header.isEmpty, string(child, kAXRoleAttribute) == kAXRowRole, !room.isInfinite, header.maxY < room.maxY {
                room = CGRect(x: room.minX, y: max(room.minY, header.maxY), width: room.width, height: room.maxY - max(room.minY, header.maxY))
            }
            try walk(child, depth: depth + 1, clip: room.isNull ? .zero : room)
        }
    }
    try walk(window, depth: 0, clip: .infinite)
    guard nodes.count < 5000 else { throw Failure("The tree has more than 5,000 elements.") }
    return (nodes, frame(window))
}

/// Takes a picture of the window with `screencapture`. It never asks for permission.
func capture(pid: pid_t, frame: CGRect, to path: String) throws {
    guard CGPreflightScreenCaptureAccess() else {
        throw Failure("No screen capture permission. Nothing was captured. Give a picture with --image and --frame.")
    }
    let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    let id = all.first { info in
        guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
        return abs(rect.minX - frame.minX) < 3 && abs(rect.minY - frame.minY) < 3 && abs(rect.width - frame.width) < 3
    }?[kCGWindowNumber as String] as? Int
    guard let id else { throw Failure("No on-screen window of process \(pid) has the frame of its accessibility window.") }
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    tool.arguments = ["-x", "-o", "-l", "\(id)", path]
    try tool.run()
    tool.waitUntilExit()
    guard tool.terminationStatus == 0, FileManager.default.fileExists(atPath: path) else {
        throw Failure("screencapture failed with status \(tool.terminationStatus).")
    }
}

public func loadImage(_ path: String) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure("Cannot read \(path)") }
    return image
}

/// Recognised lines, with boxes in the coordinates of `area`.
func recognise(_ image: CGImage, area: CGRect) -> [Line] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false  // correction would hide real differences
    request.recognitionLanguages = ["en-US"]
    try? VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { result in
        guard let best = result.topCandidates(1).first, best.confidence >= 0.3 else { return nil }
        let b = result.boundingBox  // normalised, origin bottom left
        return Line(text: best.string, box: CGRect(x: area.minX + b.minX * area.width, y: area.minY + (1 - b.maxY) * area.height,
                                                  width: b.width * area.width, height: b.height * area.height))
    }
}

/// The picture of a window. Every CGRect is in screen points.
public struct Picture {
    let window: CGRect
    let scale: Double
    let bitmap: CGContext

    public init(_ path: String, window: CGRect) throws {
        let image = try loadImage(path)
        guard let bitmap = Picture.canvas(image.width, image.height) else { throw Failure("cannot make a bitmap") }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        (self.window, self.scale, self.bitmap) = (window, Double(image.width) / window.width, bitmap)
    }

    static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    func pixels(_ part: CGRect) -> CGRect {
        CGRect(x: (part.minX - window.minX) * scale, y: (part.minY - window.minY) * scale, width: part.width * scale, height: part.height * scale)
            .integral.intersection(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
    }

    /// The whole picture. One pixel per point is too small for Vision: it loses letters at the ends of lines.
    func read() -> [Line] { read(window, zoom: max(1, 2 / scale)) }

    /// Enlarges a part, puts it on a wide margin of its own background colour and reads it.
    func read(_ part: CGRect, zoom: Double, copies: Int = 1) -> [Line] {
        let from = pixels(part)
        guard !from.isEmpty, let cut = bitmap.makeImage()?.cropping(to: from) else { return [] }
        let zoom = min(zoom, 4000 / max(from.width, from.height))
        let margin = 24.0, width = from.width * zoom, height = from.height * zoom, step = width + height * 0.1
        guard let canvas = Picture.canvas(Int(step * Double(copies - 1) + width + 2 * margin), Int(height + 2 * margin)) else { return [] }
        let back = background(from)
        canvas.setFillColor(red: Double(back[0]) / 255, green: Double(back[1]) / 255, blue: Double(back[2]) / 255, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height))
        canvas.interpolationQuality = .high
        for i in 0..<copies { canvas.draw(cut, in: CGRect(x: margin + Double(i) * step, y: margin, width: width, height: height)) }
        let real = CGRect(x: window.minX + from.minX / scale, y: window.minY + from.minY / scale, width: from.width / scale, height: from.height / scale)
        return canvas.makeImage().map { recognise($0, area: real.insetBy(dx: -margin / zoom / scale, dy: -margin / zoom / scale)) } ?? []
    }

    /// Reads five copies side by side. Vision often skips a single character, but it reads a row of them.
    func readTiled(_ part: CGRect, height: Double) -> String {
        read(part, zoom: height / max(1, pixels(part).height), copies: 5).sorted { $0.box.minX < $1.box.minX }.map(\.text).joined()
    }

    private func color(_ x: Int, _ y: Int) -> [Int] {
        let p = bitmap.data!.assumingMemoryBound(to: UInt8.self) + y * bitmap.bytesPerRow + x * 4
        return [Int(p[0]), Int(p[1]), Int(p[2])]
    }

    /// The most common colour.
    private func background(_ r: CGRect) -> [Int] {
        var counts: [Int: Int] = [:]
        for y in Int(r.minY)..<Int(r.maxY) {
            let row = bitmap.data!.assumingMemoryBound(to: UInt8.self) + y * bitmap.bytesPerRow
            for x in Int(r.minX)..<Int(r.maxX) { counts[Int(row[x * 4]) << 16 | Int(row[x * 4 + 1]) << 8 | Int(row[x * 4 + 2]), default: 0] += 1 }
        }
        let most = counts.max { $0.value < $1.value }?.key ?? 0xFFFFFF
        return [most >> 16, most >> 8 & 255, most & 255]
    }

    /// What is drawn in this part: how many pixels are not background, and the box around the strongest of them.
    func ink(_ part: CGRect, without masks: [CGRect]) -> (pixels: Int, box: CGRect) {
        let r = pixels(part)
        guard !r.isEmpty else { return (0, .zero) }
        let back = background(r), masks = masks.map(pixels).filter { $0.intersects(r) }
        var found: [(x: Int, y: Int, strength: Int)] = []
        for y in Int(r.minY)..<Int(r.maxY) {
            for x in Int(r.minX)..<Int(r.maxX) where !masks.contains(where: { $0.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) }) {
                let strength = zip(color(x, y), back).map { abs($0 - $1) }.max()!
                if strength >= 24 { found.append((x, y, strength)) }
            }
        }
        let limit = (found.map(\.strength).max() ?? 0) * 2 / 5
        let strong = found.filter { $0.strength >= limit }
        guard let left = strong.map(\.x).min(), let right = strong.map(\.x).max(), let top = strong.map(\.y).min(), let bottom = strong.map(\.y).max()
        else { return (0, .zero) }
        return (found.count, CGRect(x: window.minX + Double(left - 1) / scale, y: window.minY + Double(top - 1) / scale,
                                    width: Double(right - left + 3) / scale, height: Double(bottom - top + 3) / scale))
    }
}

/// The whole pipeline for one window. Without `frame`, it takes the picture itself and writes it to `path`.
/// With `frame`, `draw` must write the picture.
public func diff(app: String, pid: pid_t, image path: String, frame given: CGRect?, draw: () throws -> Void = {}) throws -> Report {
    typealias Try = (number: Int, before: [Node], after: [Node], picture: Picture, full: CGRect, changed: Int)
    var best: Try?
    // Read the tree, take the picture, read the tree again. Try again while elements change.
    for number in 1...5 where best?.changed != 0 {
        if number > 1 { usleep(700_000) }
        let part = given == nil ? path + ".part.png" : path
        let (before, full) = try readWindow(pid: pid)
        if given == nil { try capture(pid: pid, frame: full, to: part) } else { try draw() }
        let (after, fullAfter) = try readWindow(pid: pid)
        guard full == fullAfter else { continue }
        let picture = try Picture(part, window: given ?? full)
        let changed = Set(before.map(\.key)).symmetricDifference(after.map(\.key)).count
        if changed < best?.changed ?? .max {
            best = (number, before, after, picture, full, changed)
            if given == nil {
                try? FileManager.default.removeItem(atPath: path)
                try FileManager.default.copyItem(atPath: part, toPath: path)
            }
        }
        if given == nil { try? FileManager.default.removeItem(atPath: part) }
    }
    guard let best else { throw Failure("The window kept moving.") }
    var report = compare(app: app, before: best.before, after: best.after, picture: best.picture, full: best.full)
    report.image = URL(fileURLWithPath: path).lastPathComponent
    report.attempt = best.number
    return report
}
