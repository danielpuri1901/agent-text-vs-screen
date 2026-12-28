// A window with planted differences between the accessibility tree and the pixels.
// usage: testapp <manifest.json> <picture.png>
// It draws its own view into the picture file (no screen capture), prints its content frame and waits.
import AppKit
import AXDiffCore

final class Flipped: NSView {
    override var isFlipped: Bool { true }
}

/// Draws text. It is invisible to accessibility unless `spoken` is set.
final class Drawn: NSView {
    var text = ""
    var fill = NSColor.clear
    var spoken: String?
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        fill.setFill()
        bounds.fill()
        text.draw(at: NSPoint(x: 4, y: 3), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
    }
    override func isAccessibilityElement() -> Bool { spoken != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { spoken == nil ? .unknown : .staticText }
    override func accessibilityValue() -> Any? { spoken }
}

func picture(of text: String) -> NSImage {
    NSImage(size: NSSize(width: 260, height: 40), flipped: true) { rect in
        NSColor(calibratedRed: 1, green: 0.92, blue: 0.6, alpha: 1).setFill()
        rect.fill()
        text.draw(at: NSPoint(x: 8, y: 10), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 16), .foregroundColor: NSColor.black])
        return true
    }
}

func place(_ item: Planted, in root: NSView) {
    func add(_ view: NSView, _ width: Double = 300, _ height: Double = 24) {
        view.frame = NSRect(x: item.x, y: item.y, width: width, height: height)
        root.addSubview(view)
    }
    func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
    switch item.how {
    case "covered":
        add(label(item.tree), 200, 20)
        let cover = Drawn()
        cover.text = "Blocking banner"
        cover.fill = .lightGray
        cover.spoken = cover.text
        add(cover, 300, 28)
    case "transparent":
        let view = label(item.tree)
        view.alphaValue = 0
        add(view)
    case "clipped":
        let scroll = NSScrollView()
        let document = Flipped(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        let hidden = label(item.tree)
        hidden.frame = NSRect(x: 0, y: 40, width: 200, height: 20)  // below the 24 point high clip
        document.addSubview(hidden)
        scroll.documentView = document
        scroll.drawsBackground = false
        add(scroll, 300, 24)
    case "outside", "label":
        add(label(item.tree))
    case "drawn":
        let view = Drawn()
        view.text = item.screen
        add(view)
    case "image":
        add(NSImageView(image: picture(of: item.screen)), 260, 40)
    case "stale":
        let view = Drawn()
        view.text = item.screen
        view.spoken = item.tree
        add(view)
    case "override":
        let button = NSButton(title: item.screen, target: nil, action: nil)
        button.setAccessibilityTitle(item.tree)
        add(button, 110, 30)
    case "button": add(NSButton(title: item.screen, target: nil, action: nil), 110, 30)
    case "checkbox": add(NSButton(checkboxWithTitle: item.screen, target: nil, action: nil))
    case "radio": add(NSButton(radioButtonWithTitle: item.screen, target: nil, action: nil))
    case "field": add(NSTextField(string: item.screen), 200)
    case "popup":
        let popup = NSPopUpButton()
        popup.addItem(withTitle: item.screen)
        add(popup, 160, 26)
    case "wrapped": add(NSTextField(wrappingLabelWithString: item.screen), 250, 44)
    case "title":
        let view = label(item.screen)
        view.font = .boldSystemFont(ofSize: 26)
        add(view, 300, 36)
    case "icon":  // a description that is never drawn
        let icon = NSImageView(image: NSImage(systemSymbolName: "trash", accessibilityDescription: nil)!)
        icon.setAccessibilityElement(true)
        icon.setAccessibilityLabel(item.tree)
        add(icon, 24, 24)
    default: fatalError("unknown how: \(item.how)")
    }
}

let arguments = CommandLine.arguments
let items = try readJSON([Planted].self, from: URL(fileURLWithPath: arguments[1]))
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named: .aqua)
let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 900, height: 620), styleMask: [.titled], backing: .buffered, defer: false)
window.title = "Planted differences"
let root = Flipped(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
root.wantsLayer = true
root.layer?.backgroundColor = NSColor.white.cgColor
window.contentView = root
items.forEach { place($0, in: root) }
window.orderFrontRegardless()  // visible, but it does not take the focus

DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    root.layoutSubtreeIfNeeded()
    let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: bitmap)
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[2]))
    // Accessibility counts y from the top of the primary screen.
    let frame = window.convertToScreen(root.frame)
    let top = NSScreen.screens[0].frame.height - frame.maxY
    print("ready \(frame.minX),\(top),\(frame.width),\(frame.height)")
    fflush(stdout)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { exit(0) }  // never left running
app.run()
