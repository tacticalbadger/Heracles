import AppKit

extension BoardColor {
    /// The Mac's own colour of this name, which follows light and dark.
    var nsColor: NSColor {
        switch self {
        case .gray: .systemGray
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .teal: .systemTeal
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        }
    }
}

/// The view of one thing on a board. Every thing has one, and they are
/// the canvas's subviews in the order of the document, so that what is in
/// front in the document is drawn in front. None of them takes a click:
/// the canvas answers for all of them.
class BoardItemView: NSView {
    let itemID: String

    init(itemID: String) {
        self.itemID = itemID
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// Draw in the board's coordinates, whatever the view's own place.
    func inBoardCoordinates(_ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shift = NSAffineTransform()
        shift.translateX(by: -frame.minX, yBy: -frame.minY)
        shift.concat()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class BoardShapeView: BoardItemView {
    var shape: BoardShape = .rectangle { didSet { if shape != oldValue { needsDisplay = true } } }
    var color: BoardColor = .gray { didSet { if color != oldValue { needsDisplay = true } } }

    static func outline(_ shape: BoardShape, in rect: NSRect) -> NSBezierPath {
        switch shape {
        case .rectangle:
            return NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        case .ellipse:
            return NSBezierPath(ovalIn: rect)
        case .diamond:
            let path = NSBezierPath()
            path.move(to: NSPoint(x: rect.midX, y: rect.minY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.midY))
            path.line(to: NSPoint(x: rect.midX, y: rect.maxY))
            path.line(to: NSPoint(x: rect.minX, y: rect.midY))
            path.close()
            return path
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = Self.outline(shape, in: bounds.insetBy(dx: 1, dy: 1))
        // Its inside in a wash of its colour, its outline in the colour.
        color.nsColor.withAlphaComponent(0.12).setFill()
        path.fill()
        color.nsColor.setStroke()
        path.lineWidth = 2
        path.stroke()
    }
}

final class BoardArrowView: BoardItemView {
    var from = CGPoint.zero { didSet { if from != oldValue { needsDisplay = true } } }
    var to = CGPoint.zero { didSet { if to != oldValue { needsDisplay = true } } }
    var heads: BoardHeads = .end { didSet { if heads != oldValue { needsDisplay = true } } }
    var color: BoardColor = .gray { didSet { if color != oldValue { needsDisplay = true } } }

    static let headLength: CGFloat = 12
    static let headHalfWidth: CGFloat = 5

    override func draw(_ dirtyRect: NSRect) {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > 0.5 else { return }
        inBoardCoordinates {
            color.nsColor.setStroke()
            color.nsColor.setFill()
            let line = NSBezierPath()
            line.lineWidth = 2
            line.lineCapStyle = .round
            line.move(to: from)
            line.line(to: to)
            line.stroke()
            if heads != .none { Self.head(at: to, from: from).fill() }
            if heads == .both { Self.head(at: from, from: to).fill() }
        }
    }

    /// The head of an arrow at `tip`, pointing away from `tail`.
    static func head(at tip: CGPoint, from tail: CGPoint) -> NSBezierPath {
        let length = max(hypot(tip.x - tail.x, tip.y - tail.y), 0.001)
        let along = CGPoint(x: (tip.x - tail.x) / length, y: (tip.y - tail.y) / length)
        let base = CGPoint(x: tip.x - along.x * headLength, y: tip.y - along.y * headLength)
        let across = CGPoint(x: -along.y * headHalfWidth, y: along.x * headHalfWidth)
        let path = NSBezierPath()
        path.move(to: tip)
        path.line(to: CGPoint(x: base.x + across.x, y: base.y + across.y))
        path.line(to: CGPoint(x: base.x - across.x, y: base.y - across.y))
        path.close()
        return path
    }
}

final class BoardInkView: BoardItemView {
    var points: [CGPoint] = [] { didSet { if points != oldValue { needsDisplay = true } } }
    var width: CGFloat = 3 { didSet { if width != oldValue { needsDisplay = true } } }
    var color: BoardColor = .gray { didSet { if color != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        guard !points.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        inBoardCoordinates {
            context.addPath(BoardInk.path(points))
            context.setStrokeColor(color.nsColor.cgColor)
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }
}

/// A note of the library on a board: its icon and its name, in one line.
final class BoardLinkView: BoardItemView {
    var title = "" { didSet { if title != oldValue { needsDisplay = true } } }
    var icon: String? { didSet { if icon != oldValue { needsDisplay = true } } }
    var symbol = "doc.text" { didSet { if symbol != oldValue { needsDisplay = true } } }
    /// The note it names is gone.
    var isMissing = false { didSet { if isMissing != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.setFill()
        body.fill()
        NSColor.separatorColor.setStroke()
        body.lineWidth = 1
        body.stroke()

        let ink = isMissing ? NSColor.tertiaryLabelColor : NSColor.labelColor
        var x: CGFloat = 12
        if let icon, !icon.isEmpty, !isMissing {
            let drawn = NSAttributedString(string: icon, attributes: [.font: NSFont.systemFont(ofSize: 15)])
            drawn.draw(at: NSPoint(x: x, y: (bounds.height - drawn.size().height) / 2))
            x += drawn.size().width + 8
        } else if let image = NSImage(systemSymbolName: isMissing ? "questionmark.square.dashed" : symbol, accessibilityDescription: nil) {
            let configured = image.withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) ?? image
            let size = configured.size
            let place = NSRect(x: x, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            // Tinted to the text's colour.
            let tinted = NSImage(size: size, flipped: false) { rect in
                configured.draw(in: rect)
                NSColor.secondaryLabelColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += size.width + 8
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let name = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: ink, .paragraphStyle: style,
        ])
        let height = name.size().height
        name.draw(in: NSRect(x: x, y: (bounds.height - height) / 2, width: max(bounds.width - x - 12, 0), height: height))
    }
}

/// Stands for something in the document that this version does not know.
/// It keeps the thing's place in the order and shows nothing.
final class BoardUnknownView: BoardItemView {
    override func draw(_ dirtyRect: NSRect) {}
}

/// Lies over everything on the canvas and shows what is selected, and what
/// a drag is doing. It draws in the board's coordinates and takes no click.
final class BoardOverlayView: NSView {
    weak var controller: WhiteboardController?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The side of a handle, and the width of a line, as they should look
    /// on the screen: the same at every zoom.
    private func onScreen(_ points: CGFloat) -> CGFloat {
        points / max(controller?.zoom ?? 1, 0.01)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let controller else { return }
        let accent = NSColor.controlAccentColor
        for id in controller.selection.sorted() {
            guard let item = controller.document.item(id), let frame = controller.document.frame(of: item, controller.layout) else { continue }
            accent.setStroke()
            if case .arrow = item.kind, let ends = controller.document.ends(of: item, controller.layout) {
                // An arrow is shown selected by its two ends.
                for end in [ends.from, ends.to] { drawHandle(at: end, round: true) }
                continue
            }
            let outline = NSBezierPath(rect: frame.insetBy(dx: -onScreen(2), dy: -onScreen(2)))
            outline.lineWidth = onScreen(1.5)
            outline.stroke()
        }
        for handle in controller.handlePoints() { drawHandle(at: handle, round: false) }

        if let target = controller.joinTarget, let frame = controller.document.frame(of: target, controller.layout) {
            accent.setStroke()
            let outline = NSBezierPath(roundedRect: frame.insetBy(dx: -onScreen(4), dy: -onScreen(4)), xRadius: onScreen(6), yRadius: onScreen(6))
            outline.lineWidth = onScreen(2.5)
            outline.stroke()
        }
        if let box = controller.box {
            accent.withAlphaComponent(0.12).setFill()
            box.fill()
            accent.withAlphaComponent(0.7).setStroke()
            let edge = NSBezierPath(rect: box)
            edge.lineWidth = onScreen(1)
            edge.stroke()
        }
        NSColor.systemPink.setStroke()
        for guide in controller.guides {
            let line = NSBezierPath()
            line.lineWidth = onScreen(1)
            if guide.isVertical {
                line.move(to: NSPoint(x: guide.position, y: guide.from))
                line.line(to: NSPoint(x: guide.position, y: guide.to))
            } else {
                line.move(to: NSPoint(x: guide.from, y: guide.position))
                line.line(to: NSPoint(x: guide.to, y: guide.position))
            }
            line.stroke()
        }
    }

    private func drawHandle(at point: CGPoint, round: Bool) {
        let side = onScreen(8)
        let rect = NSRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        let path = round ? NSBezierPath(ovalIn: rect) : NSBezierPath(rect: rect)
        NSColor.white.setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = onScreen(1.5)
        path.stroke()
    }
}

/// The canvas of a whiteboard: the document view of a scroll view that
/// magnifies. Its own coordinates are the board's, so a thing's view sits
/// where the document says. It answers for every click on it, wherever
/// the click lands, except in the card that is being typed in.
final class WhiteboardCanvasView: NSView {
    weak var controller: WhiteboardController?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // A note from the sidebar, and picture files from the Finder.
        registerForDraggedTypes([.sidebarNote, .fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Drags from outside

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        controller?.dragOperation(for: sender.draggingPasteboard) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        controller?.dragOperation(for: sender.draggingPasteboard) ?? []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        controller?.takeDrop(from: sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil)) ?? false
    }

    /// The colour of the canvas: a little off the white of a card, so that
    /// a card stands out on it, and near black in the dark.
    static let paper = NSColor(name: "whiteboard paper") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0.11, alpha: 1) : NSColor(white: 0.955, alpha: 1)
    }

    /// How far apart the dots are.
    static let grid: CGFloat = 24
    /// True while the board is drawn to be written out: the dots are the
    /// screen's, and are left out.
    var isExporting = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // A click in the card being typed in goes to its text.
        if let typing = controller?.editingCardView, hit === typing || hit.isDescendant(of: typing) { return hit }
        return self
    }

    override func draw(_ dirtyRect: NSRect) {
        Self.paper.setFill()
        dirtyRect.fill()
        // A faint grid of dots, to show which way the canvas is moving.
        // Too small to be worth drawing when the board is far away.
        guard !isExporting, (controller?.zoom ?? 1) >= 0.4 else { return }
        NSColor.tertiaryLabelColor.withAlphaComponent(0.35).setFill()
        let step = Self.grid
        var y = (dirtyRect.minY / step).rounded(.down) * step
        while y <= dirtyRect.maxY {
            var x = (dirtyRect.minX / step).rounded(.down) * step
            while x <= dirtyRect.maxX {
                NSRect(x: x - 1, y: y - 1, width: 2, height: 2).fill()
                x += step
            }
            y += step
        }
    }

    override func becomeFirstResponder() -> Bool {
        controller?.canvasDidFocus()
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if let window { NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        controller?.canvasDidMoveToWindow()
        // A click in a window that is not in front makes it so before it
        // reaches the canvas, which may have had that window's keyboard
        // all along and so hears of nothing else.
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        controller?.windowBecameKey()
    }

    // MARK: The mouse

    private func boardPoint(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        controller?.pointerDown(at: boardPoint(event), modifiers: event.modifierFlags, clicks: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.pointerDragged(to: boardPoint(event), modifiers: event.modifierFlags)
    }

    override func mouseUp(with event: NSEvent) {
        controller?.pointerUp(at: boardPoint(event), modifiers: event.modifierFlags)
    }

    override func scrollWheel(with event: NSEvent) {
        // With Command the wheel zooms, about the place under the pointer.
        guard event.modifierFlags.contains(.command), let controller else {
            super.scrollWheel(with: event)
            return
        }
        controller.scrollZoom(by: event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1), at: boardPoint(event))
    }

    // MARK: The keyboard

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49, event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            // Space held: a drag moves the canvas.
            controller?.isSpaceDown = true
            return
        }
        if controller?.keyDown(event) != true { super.keyDown(with: event) }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { controller?.isSpaceDown = false }
        super.keyUp(with: event)
    }

    override func resignFirstResponder() -> Bool {
        controller?.isSpaceDown = false
        return true
    }

    // The Edit menu's items arrive here by the chain of responders, while
    // the canvas has the keyboard.
    @objc func copy(_ sender: Any?) { controller?.perform(.copy) }
    @objc func cut(_ sender: Any?) { controller?.perform(.cut) }
    @objc func paste(_ sender: Any?) { controller?.perform(.paste) }
    @objc func delete(_ sender: Any?) { controller?.perform(.delete) }
    @objc func undo(_ sender: Any?) { controller?.perform(.undo) }
    @objc func redo(_ sender: Any?) { controller?.perform(.redo) }
    override func selectAll(_ sender: Any?) { controller?.perform(.selectAll) }
}

extension WhiteboardCanvasView: NSUserInterfaceValidations {
    func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        guard let controller else { return false }
        switch item.action {
        case #selector(copy(_:)): return controller.canPerform(.copy)
        case #selector(cut(_:)): return controller.canPerform(.cut)
        case #selector(paste(_:)): return controller.canPerform(.paste)
        case #selector(delete(_:)): return controller.canPerform(.delete)
        case #selector(undo(_:)): return controller.canPerform(.undo)
        case #selector(redo(_:)): return controller.canPerform(.redo)
        case #selector(selectAll(_:)): return controller.canPerform(.selectAll)
        default: return true
        }
    }
}
