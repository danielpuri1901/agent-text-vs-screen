import CoreGraphics
import Foundation

/// One accessibility element. Frames are in screen points, origin top left.
public struct Node {
    public var role: String
    public var frame: CGRect
    /// AXValue of a text element or AXTitle of a control: text the app should draw.
    public var displayed: String?
    /// AXDescription and AXHelp: labels that may never be drawn.
    public var descriptions: [String] = []
    /// Any other string. Used only to decide whether screen text is in the tree.
    public var other: [String] = []
    /// The part of the screen where the scroll areas around this element let it show.
    public var clip = CGRect.infinite

    var texts: [String] { [displayed].compactMap { $0 } + descriptions + other }
    var key: String { "\(role)|\(frame)|\(clip)|\(texts)" }

    public init(role: String, frame: CGRect) { (self.role, self.frame) = (role, frame) }
}

/// One line that text recognition found in the picture.
public struct Line {
    public var text: String
    public var box: CGRect
}

public struct Finding: Codable {
    public var kind: String  // tree-only, screen-only, differs, scrolled-away, unreadable
    public var role: String
    public var tree_text: String
    public var screen_text: String
    public var frame: [Double]  // x, y, width, height relative to the window picture
    public var scroll_area: [Double]?  // the same for the visible part of the scroll areas around the element
    public var near: [String]          // tree texts at this place, smallest element first
}

public struct Counts: Codable {
    public var total = 0, visible = 0
    public var tree_only = 0, differs = 0  // in view according to the tree, but not visible
    public var scrolled_away = 0
    public var changed = 0, unreadable = 0  // the tool cannot say anything about these
}

public struct Report: Codable {
    public var app: String
    public var group = ""  // held-out, or old: version 1 also ran on these apps
    public var status = "ok"
    public var error = ""
    public var image = ""
    public var window = [0.0, 0.0]
    public var nodes = 0
    public var ocr_lines = 0
    public var displayed = Counts()
    public var descriptions = Counts()
    public var screen_only = 0
    public var unreadable_lines = 0
    public var attempt = 1  // which of the five tries had the fewest changes
    public var findings: [Finding] = []
    public var unreadable: [Finding] = []
    public init(app: String) { self.app = app }
}

/// One thing that the test app puts on screen. `manifest.json` lists them all.
public struct Planted: Codable {
    public var kind: String  // tree-only, screen-only, differs, scrolled-away, match (a normal control) or live (always changing)
    public var how: String
    public var x, y: Double  // from the top left of the window content
    public var tree: String
    public var screen: String
}

public func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(value).write(to: url)
}

public func readJSON<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: url))
}
