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
    let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    guard let window = windows.max(by: { frame($0).width * frame($0).height < frame($1).width * frame($1).height }) else {
        throw Failure("Process \(pid) has no accessibility window.")
    }
    var nodes: [Node] = []
    var seen = Set<AXUIElement>()
    func walk(_ element: AXUIElement, depth: Int) {
        guard depth < 40, nodes.count < 5000, seen.insert(element).inserted else { return }
        let role = string(element, kAXRoleAttribute) ?? ""
        if menuRoles.contains(role) || string(element, kAXSubroleAttribute) == "AXSecureTextField" { return }
        let value = string(element, kAXValueAttribute), title = string(element, kAXTitleAttribute)
        var node = Node(role: role, frame: frame(element))
        if textRoles.contains(role) { node.displayed = value }
        if controlRoles.contains(role) { node.displayed = title }
        for name in [kAXDescriptionAttribute, kAXHelpAttribute] {
            if let text = string(element, name), !node.descriptions.contains(text) { node.descriptions.append(text) }
        }
        node.other = [value, title, string(element, "AXPlaceholderValue")].compactMap { $0 }.filter { $0 != node.displayed }
        nodes.append(node)
        for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, depth: depth + 1) }
    }
    walk(window, depth: 0)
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

/// Cuts `part` (screen points) out of the window picture, enlarges it and reads it.
func recognise(_ image: CGImage, window: CGRect, part: CGRect) -> [Line] {
    let scale = CGFloat(image.width) / window.width
    let area = part.insetBy(dx: -2, dy: -2).intersection(window)
    let pixels = CGRect(x: (area.minX - window.minX) * scale, y: (area.minY - window.minY) * scale,
                        width: area.width * scale, height: area.height * scale).integral
    guard let cut = image.cropping(to: pixels) else { return [] }
    let zoom = max(1, min(4, 128 / CGFloat(cut.height)))
    let width = Int(CGFloat(cut.width) * zoom), height = Int(CGFloat(cut.height) * zoom)
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return [] }
    context.interpolationQuality = .high
    context.draw(cut, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let large = context.makeImage() else { return [] }
    return recognise(large, area: area)
}

/// The whole pipeline for one window. Without `frame`, it takes the picture itself and writes it to `path`.
/// With `frame`, `draw` must write the picture.
public func diff(app: String, pid: pid_t, image path: String, frame given: CGRect?, draw: () throws -> Void = {}) throws -> Report {
    let (nodes, windowFrame) = try readWindow(pid: pid)
    let frame = given ?? windowFrame
    if given == nil { try capture(pid: pid, frame: frame, to: path) } else { try draw() }
    let picture = try loadImage(path)
    var report = compare(app: app, nodes: nodes, lines: recognise(picture, area: frame),
                         window: frame, full: windowFrame) {
        recognise(picture, window: frame, part: $0)
    }
    report.image = URL(fileURLWithPath: path).lastPathComponent
    return report
}
