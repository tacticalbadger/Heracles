import AppKit

/// The canvas of a mind map: the document view of a scroll view that
/// magnifies. Its own coordinates are the layout's. It draws every topic,
/// line and frame itself from the layout, and answers for every click on
/// it: what is under the pointer is worked out from the layout, never from
/// a view.
final class MindMapCanvasView: NSView {
    weak var controller: MindMapController?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // A note from the sidebar, and picture files from the Finder.
        registerForDraggedTypes([.sidebarNote, .fileURL])
        // The pointer moving with no button down, for the fold dot of the
        // topic under it. Over what can be seen, wherever that is.
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// The text view a title is typed in takes the clicks that land in it
    /// while it shows. Every other click is the canvas's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if let text = controller?.textView, !text.isHidden, hit === text || hit.isDescendant(of: text) { return hit }
        return self
    }

    /// A title whose type would be under 4 points on the screen is drawn as
    /// a bar: text that small cannot be read, and costs the most to draw.
    static func drawsAsBar(fontSize: CGFloat, zoom: CGFloat) -> Bool {
        fontSize * zoom < 4
    }

    /// The text on a solid fill: black on a light colour and white on a
    /// dark one, the colour taken as it is in this appearance.
    static func textColor(on fill: NSColor, in appearance: NSAppearance) -> NSColor {
        var luminance: CGFloat = 0
        appearance.performAsCurrentDrawingAppearance {
            guard let colour = fill.usingColorSpace(.sRGB) else { return }
            // The relative luminance of the colour's light, not of its numbers.
            func linear(_ value: CGFloat) -> CGFloat {
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            luminance = 0.2126 * linear(colour.redComponent) + 0.7152 * linear(colour.greenComponent)
                + 0.0722 * linear(colour.blueComponent)
        }
        return luminance > 0.6 ? .black : .white
    }

    // MARK: Drags from outside

    // While a drag is over the canvas, where it would land is marked.

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        controller?.dragHovers(sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil)) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        controller?.dragHovers(sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil)) ?? []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        controller?.dragEnded()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        controller?.dragEnded()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        controller?.takeDrop(from: sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil)) ?? false
    }

    // MARK: The window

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

    /// The signs' images were made in the colours of the appearance that
    /// is going.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        controller?.signImages.removeAll()
    }

    // MARK: The mouse

    private func mapPoint(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        controller?.pointerDown(at: mapPoint(event), modifiers: event.modifierFlags, clicks: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.pointerDragged(to: mapPoint(event), modifiers: event.modifierFlags)
    }

    override func mouseUp(with event: NSEvent) {
        controller?.pointerUp(at: mapPoint(event), modifiers: event.modifierFlags)
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.pointerMoved(to: mapPoint(event))
    }

    override func mouseExited(with event: NSEvent) {
        controller?.hovered = nil
    }

    /// The right-click menu: what a topic can carry, or, on empty canvas,
    /// what can be put there. Worked out from the layout, as a click is.
    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.context(at: mapPoint(event))
    }

    /// A crosshair while a relationship is being drawn.
    override func resetCursorRects() {
        super.resetCursorRects()
        if controller?.isDrawingRelationship == true { addCursorRect(visibleRect, cursor: .crosshair) }
    }

    override func scrollWheel(with event: NSEvent) {
        // With Command the wheel zooms, about the place under the pointer.
        guard event.modifierFlags.contains(.command), let controller else {
            super.scrollWheel(with: event)
            return
        }
        controller.scrollZoom(by: event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1), at: mapPoint(event))
    }

    // MARK: The keyboard

    override func keyDown(with event: NSEvent) {
        // Escape lets go of a drag in hand before it means anything else.
        if event.keyCode == 53, controller?.cancelPointer() == true { return }
        if controller?.keyDown(event) != true { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) {
        if controller?.cancelPointer() != true { super.cancelOperation(sender) }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { controller?.isSpaceDown = false }
        super.keyUp(with: event)
    }

    override func resignFirstResponder() -> Bool {
        // A Space let go of somewhere else is never heard of here.
        controller?.isSpaceDown = false
        let resigned = super.resignFirstResponder()
        if resigned { controller?.canvasLostKeyboard() }
        return resigned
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

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        WhiteboardCanvasView.paper.setFill()
        dirtyRect.fill()
        guard let controller else { return }
        MapDrawing(controller: controller, dirty: dirtyRect).draw()
    }
}

extension MindMapCanvasView: NSUserInterfaceValidations {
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
