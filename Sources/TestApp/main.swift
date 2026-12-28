// A window with planted differences between the accessibility tree and the pixels.
// usage: testapp <manifest.json> <picture.png>
// It prints its content frame and waits. For each line on stdin it draws its own view into the picture file
// (no screen capture) and prints "drawn".
import AppKit
import AXDiffCore

final class Flipped: NSView {
    override var isFlipped: Bool { true }
}

/// Draws text. It is invisible to accessibility unless `spoken` is set.
final class Drawn: NSView {
    var text = ""
    var fill = NSColor.clear
    var ink = NSColor.black
    var size = 15.0
    var spoken: String?
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        fill.setFill()
        bounds.fill()
        text.draw(at: NSPoint(x: 4, y: 3), withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: ink])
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

/// The scrolled table. It shows three rows, the other rows lie over the panel below it.
let table = NSScrollView(frame: NSRect(x: 920, y: 290, width: 340, height: 60))

/// A list that is sorted again five times a second. New rows come in at the top, like in a process list.
final class Live: NSView {
    let labels = (0..<4).map { _ in NSTextField(labelWithString: "") }
    var newest = 1000
    override var isFlipped: Bool { true }
    func start() {
        for (i, label) in labels.enumerated() {
            label.frame = NSRect(x: 0, y: Double(i) * 20, width: 150, height: 18)
            addSubview(label)
        }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [self] _ in sort() }
        RunLoop.main.add(timer, forMode: .common)
        sort()
    }
    func sort() {
        newest += 1
        for (i, label) in labels.enumerated() { label.stringValue = "Job \(newest - i) running" }
    }
}

/// A real table with a header. It is scrolled down, so some rows lie under the header and some below the table.
final class Files: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let names = ["Quarter report", "Holiday plan", "Rental contract", "Music lesson", "Garden photos", "Tax letter", "Train tickets", "Recipe book"]
    let scroll = NSScrollView()
    let view = NSTableView()
    override init() {
        super.init()
        for (id, width) in [("Name", 120.0), ("Copies", 60)] {
            let column = NSTableColumn(identifier: .init(id))
            (column.title, column.width) = (id, width)
            view.addTableColumn(column)
        }
        (view.dataSource, view.delegate, view.style, view.rowHeight) = (self, self, .plain, 18)
        (scroll.documentView, scroll.hasVerticalScroller) = (view, true)
    }
    func numberOfRows(in _: NSTableView) -> Int { names.count }
    func tableView(_: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        NSTextField(labelWithString: column?.title == "Name" ? names[row] : "\(row + 1)")
    }
}
let files = Files()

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
    case "display":
        let view = Drawn()
        (view.text, view.spoken, view.fill, view.ink, view.size) = (item.screen, item.tree, .darkGray, .white, 36)
        add(view, 30, 48)
    case "key":
        let button = NSButton(title: item.screen, target: nil, action: nil)
        button.setAccessibilityTitle(item.tree)
        add(button, 40, 30)
    case "segment":
        let button = NSButton(title: item.screen, target: nil, action: nil)
        button.isBordered = false
        button.font = .systemFont(ofSize: 11.5)
        button.contentTintColor = .darkGray
        add(button, button.intrinsicContentSize.width, 18)
    case "search":
        let field = NSSearchField()
        field.placeholderString = "Search"
        add(field, 200, 26)
    case "cell":
        let view = label(item.screen)
        view.alignment = .right
        add(view, 50, 18)
    case "stale cell":
        let view = Drawn()
        (view.text, view.spoken, view.size) = (item.screen, item.tree, 13)
        add(view, 50, 18)
    case "faint digit":
        let view = label(item.tree)
        view.alphaValue = 0
        add(view, 50, 18)
    case "row":
        if table.superview == nil {
            table.documentView = Flipped(frame: NSRect(x: 0, y: 0, width: 340, height: 180))
            table.drawsBackground = false
            root.addSubview(table)
        }
        let view = label(item.tree)
        view.frame = NSRect(x: item.x - table.frame.minX, y: item.y - table.frame.minY, width: 200, height: 18)
        table.documentView!.addSubview(view)
    case "small":
        let view = label(item.screen)
        view.font = .systemFont(ofSize: 9)
        view.textColor = .gray
        add(view, 210, 13)
    case "tiny":
        let view = label(item.screen)
        view.font = NSFont(name: "Georgia-Italic", size: 7)
        view.textColor = .lightGray
        add(view, 160, 11)
    case "small drawn", "small stale":
        let view = Drawn()
        (view.text, view.size, view.ink) = (item.screen, 9, .gray)
        if item.kind == "differs" { view.spoken = item.tree }
        add(view, 210, 18)
    case "live":
        let view = Live()
        add(view, 150, 80)
        view.start()
    case "document":
        let view = NSTextView()
        view.string = item.screen
        view.isRichText = false
        add(view, 160, 60)
    case "table":
        add(files.scroll, 210, 100)
        files.view.selectRowIndexes([4], byExtendingSelection: false)
        // The first visible row is the fifth, right below the header.
        DispatchQueue.main.async { files.view.scroll(NSPoint(x: 0, y: files.view.rect(ofRow: 4).minY - files.scroll.contentView.contentInsets.top)) }
    case "table row": break  // a row of the table above
    case "cut end", "cut middle":
        let view = label(item.tree)
        view.lineBreakMode = item.how == "cut end" ? .byTruncatingTail : .byTruncatingMiddle
        add(view, 130, 18)
    case "disabled":
        let button = NSButton(title: item.screen, target: nil, action: nil)
        button.isEnabled = false
        add(button, 110, 30)
    case "date":
        let picker = NSDatePicker()
        picker.dateValue = Date(timeIntervalSince1970: 1_700_000_000)
        add(picker, 190, 26)
    case "long document":
        let scroll = NSTextView.scrollableTextView()
        (scroll.documentView as! NSTextView).string = item.tree
        add(scroll, 200, 60)
    default: fatalError("unknown how: \(item.how)")
    }
}

let arguments = CommandLine.arguments
let items = try readJSON([Planted].self, from: URL(fileURLWithPath: arguments[1]))
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named: .aqua)
let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 1300, height: 620), styleMask: [.titled], backing: .buffered, defer: false)
window.title = "Planted differences"
let root = Flipped(frame: NSRect(x: 0, y: 0, width: 1300, height: 620))
root.wantsLayer = true
root.layer?.backgroundColor = NSColor.white.cgColor
window.contentView = root
items.forEach { place($0, in: root) }
window.orderFrontRegardless()  // visible, but it does not take the focus

DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    // Accessibility counts y from the top of the primary screen.
    let frame = window.convertToScreen(root.frame)
    let top = NSScreen.screens[0].frame.height - frame.maxY
    print("ready \(frame.minX),\(top),\(frame.width),\(frame.height)")
    fflush(stdout)
}
Thread.detachNewThread {
    while readLine() != nil {
        DispatchQueue.main.sync {
            // One pixel per point, like the display of the CI runner. This is harder to read than a Retina picture.
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(root.bounds.width), pixelsHigh: Int(root.bounds.height),
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            root.cacheDisplay(in: root.bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[2]))
        }
        print("drawn")
        fflush(stdout)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 180) { exit(0) }  // never left running
app.run()
