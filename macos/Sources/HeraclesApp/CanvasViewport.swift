import AppKit

/// A canvas in a scroll view that pans, zooms, and has no edge: whatever
/// is on it, there is always a screen more to scroll into. A whiteboard
/// and a mind map are each drawn on one.
///
/// It knows nothing of what the canvas shows. It asks its owner where
/// everything on the canvas is, through `contentBounds`, and tells it
/// when the canvas is given more room, when the zoom changes, when the
/// pane changes size and when what is in view moves.
@MainActor
final class CanvasViewport: NSObject {
    static let zoomRange: ClosedRange<CGFloat> = 0.1...4
    static let zoomStep: CGFloat = 1.25
    /// Room left round what is on the canvas when it is fitted to the pane.
    static let fitMargin: CGFloat = 40

    /// The view to put in a pane.
    let scrollView = NSScrollView()
    let canvas: NSView
    private(set) var zoom: CGFloat = 1

    /// Everything on the canvas, in its coordinates. `nil` with nothing on it.
    var contentBounds: () -> CGRect? = { nil }
    /// The canvas was given this room, in its coordinates.
    var extentChanged: (CGRect) -> Void = { _ in }
    var zoomChanged: (CGFloat) -> Void = { _ in }
    /// The pane changed size. Called before anything is placed or fitted.
    var resized: () -> Void = {}
    /// What is in view changed: a scroll, a zoom, a new size.
    var moved: () -> Void = {}

    /// False for a canvas that is only ever at its true size: the zoom
    /// calls do nothing, and fitting only scrolls.
    var allowsZoom = true {
        didSet {
            guard allowsZoom != oldValue else { return }
            scrollView.allowsMagnification = allowsZoom
            if !allowsZoom { setZoom(1) }
        }
    }

    /// A canvas that is a list, laid out from (0, 0): its first row this
    /// far in from the pane's top left, as wide as the pane, and scrolled
    /// only up and down, as far as there is anything. `nil` for the
    /// endless canvas.
    var listInset: CGSize? {
        didSet {
            guard listInset != oldValue else { return }
            scrollView.hasHorizontalScroller = listInset == nil
            scrollView.horizontalScrollElasticity = listInset == nil ? .automatic : .none
            fitExtent()
        }
    }

    /// The part of the canvas there is room for.
    private(set) var extent = CGRect.zero
    /// Where the canvas is still to be put in view, once its pane has a
    /// window and a size: a canvas is given what is on it before either.
    private enum Placing {
        case done
        /// Just loaded: with nothing on it, its origin in the middle;
        /// otherwise fitted to the pane.
        case fresh
        /// Back where the reader was.
        case back(origin: CGPoint, zoom: CGFloat)
    }
    private var placing = Placing.done
    private var isFitScheduled = false

    init(canvas: NSView) {
        self.canvas = canvas
        super.init()
        scrollView.documentView = canvas
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Self.zoomRange.lowerBound
        scrollView.maxMagnification = Self.zoomRange.upperBound
        scrollView.postsFrameChangedNotifications = true

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(magnified), name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
        center.addObserver(self, selector: #selector(scrolled), name: NSScrollView.didEndLiveScrollNotification, object: scrollView)
        center.addObserver(self, selector: #selector(paneResized), name: NSView.frameDidChangeNotification, object: scrollView)
        scrollView.contentView.postsFrameChangedNotifications = true
        center.addObserver(self, selector: #selector(paneResized), name: NSView.frameDidChangeNotification, object: scrollView.contentView)
        // Every move of what is in view, live scrolling and magnifying included.
        scrollView.contentView.postsBoundsChangedNotifications = true
        center.addObserver(self, selector: #selector(boundsMoved), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        fitExtent()
    }

    // MARK: The canvas's reach

    /// What can be seen of the canvas, in its coordinates.
    var visible: CGRect { canvas.visibleRect }

    /// The size of what the pane shows, in the canvas's points.
    private var screen: CGSize {
        let size = scrollView.contentView.bounds.size
        return size.width > 1 && size.height > 1 ? size : CGSize(width: 800, height: 600)
    }

    /// Give the canvas room for everything on it, for what is in view, and
    /// for a screen more on every side. That is what makes it endless:
    /// there is always further to scroll.
    func fitExtent(covering more: CGRect? = nil, screen ahead: CGSize? = nil) {
        let visible = visible
        let screen = ahead ?? self.screen
        var needed: CGRect
        if let inset = listInset {
            // A list: from its top left to below its last row, and never
            // shorter than the pane.
            let top = -inset.height
            let bottom = max((contentBounds()?.maxY ?? 0) + inset.height, top + screen.height)
            needed = CGRect(x: -inset.width, y: top, width: screen.width, height: bottom - top).integral
        } else {
            needed = contentBounds() ?? CGRect(origin: visible.origin, size: .zero)
            if !visible.isEmpty { needed = needed.union(visible) }
            if let more { needed = needed.union(more) }
            needed = needed.insetBy(dx: -screen.width, dy: -screen.height).integral
        }
        guard needed != extent else { return }
        extent = needed
        canvas.setFrameSize(needed.size)
        canvas.setBoundsOrigin(needed.origin)
        extentChanged(needed)
        // What was in view stays in view.
        if !visible.isEmpty { scroll(to: visible.origin) }
        canvas.needsDisplay = true
    }

    /// Scroll so that a point of the canvas is at the pane's top left. A
    /// list is kept to its left edge and to the rows it has.
    private func scroll(to origin: CGPoint) {
        var origin = origin
        if listInset != nil {
            origin.x = extent.minX
            origin.y = min(max(origin.y, extent.minY), max(extent.maxY - screen.height, extent.minY))
        }
        canvas.scroll(origin)
    }

    /// Move what is in view by this much of the canvas.
    func pan(by delta: CGSize) {
        let visible = visible
        let origin = CGPoint(x: visible.minX + delta.width, y: visible.minY + delta.height)
        fitExtent(covering: CGRect(origin: origin, size: visible.size))
        scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Scroll so that a point of the canvas is in the middle of the pane.
    func center(on point: CGPoint) {
        let screen = screen
        let origin = CGPoint(x: point.x - screen.width / 2, y: point.y - screen.height / 2)
        fitExtent(covering: CGRect(origin: origin, size: screen))
        scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Scroll only as far as it takes to bring a rect of the canvas into
    /// view, and not at all when it is in view already. One bigger than
    /// the view has its top left brought in.
    func show(_ rect: CGRect) {
        let visible = visible
        guard !visible.isEmpty else { return }
        func along(_ low: CGFloat, _ high: CGFloat, _ start: CGFloat, _ length: CGFloat) -> CGFloat {
            if high - low > length || low < start { return low }
            if high > start + length { return high - length }
            return start
        }
        let origin = CGPoint(
            x: along(rect.minX, rect.maxX, visible.minX, visible.width),
            y: along(rect.minY, rect.maxY, visible.minY, visible.height))
        guard origin != visible.origin else { return }
        fitExtent(covering: CGRect(origin: origin, size: visible.size))
        scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Scroll so that a point of the canvas is at a place in the pane,
    /// measured in the pane's points from its top left: what keeps the
    /// thing under the pointer under it when the canvas changes.
    func keep(_ point: CGPoint, at screen: CGPoint) {
        let scale = max(scrollView.magnification, Self.zoomRange.lowerBound)
        let origin = CGPoint(x: point.x - screen.x / scale, y: point.y - screen.y / scale)
        fitExtent(covering: CGRect(origin: origin, size: self.screen))
        scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Where the reader is: the top left of what is in view, and the zoom.
    var place: (origin: CGPoint, zoom: CGFloat) { (visible.origin, zoom) }

    func restore(origin: CGPoint, zoom scale: CGFloat) {
        placing = .back(origin: origin, zoom: scale)
        placeIfPossible()
    }

    /// Put a canvas just loaded in view: with nothing on it, its origin in
    /// the middle at its true size; otherwise fitted to the pane and no
    /// closer than its true size. As soon as the pane can show it.
    func placeFresh() {
        placing = .fresh
        placeIfPossible()
    }

    /// Put the canvas in view, if that is still to be done and can be: a
    /// canvas just loaded, or back where the reader was. Not before the
    /// pane has a window and a size, which come after the canvas has what
    /// is on it. Once.
    func placeIfPossible() {
        guard scrollView.contentView.bounds.width > 1, scrollView.contentView.bounds.height > 1, scrollView.window != nil else { return }
        let wanted = placing
        placing = .done
        switch wanted {
        case .done:
            break
        case .fresh:
            if contentBounds() == nil {
                setZoom(1)
                center(on: .zero)
            } else {
                zoomToFit()
            }
        case .back(let origin, let scale):
            setZoom(scale)
            fitExtent(covering: CGRect(origin: origin, size: screen))
            scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    /// The canvas was put in a window: its pane is on the screen.
    func canvasDidMoveToWindow() {
        placeIfPossible()
        // And once more when the window has laid its views out.
        DispatchQueue.main.async { [weak self] in self?.placeIfPossible() }
    }

    @objc private func paneResized() {
        // The owner first: it may have views to fit to the new size.
        resized()
        placeIfPossible()
        moved()
        // The canvas's room is seen to when the scroll view has finished
        // with its new size, not in the middle of it: changing the canvas
        // then moves what is in view.
        guard !isFitScheduled else { return }
        isFitScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.isFitScheduled = false
            self?.fitExtent()
        }
    }

    @objc private func scrolled() {
        fitExtent()
    }

    @objc private func boundsMoved() {
        moved()
    }

    @objc private func magnified() {
        zoom = min(max(scrollView.magnification, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        zoomChanged(zoom)
        fitExtent()
        canvas.needsDisplay = true
    }

    // MARK: Zoom

    func zoomIn() { zoom(to: zoom * Self.zoomStep, around: nil) }

    func zoomOut() { zoom(to: zoom / Self.zoomStep, around: nil) }

    func actualSize() { zoom(to: 1, around: nil) }

    /// Zoom, keeping a point of the canvas where it is on the screen: the
    /// middle of what is in view, when none is given.
    func zoom(to scale: CGFloat, around point: CGPoint?) {
        guard allowsZoom else { return }
        let scale = min(max(scale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let visible = visible
        let anchor = point ?? CGPoint(x: visible.midX, y: visible.midY)
        // Room first for what will be in view, which is more when zooming out.
        let content = scrollView.contentSize
        let ahead = CGSize(width: content.width / scale, height: content.height / scale)
        fitExtent(covering: CGRect(x: anchor.x - ahead.width, y: anchor.y - ahead.height, width: ahead.width * 2, height: ahead.height * 2), screen: ahead)
        scrollView.setMagnification(scale, centeredAt: canvas.convert(anchor, to: scrollView.contentView))
        magnified()
    }

    /// Command with the scroll wheel: closer or further, about the place
    /// under the pointer.
    func scrollZoom(by amount: CGFloat, at point: CGPoint) {
        guard allowsZoom else { return }
        zoom(to: zoom * (1 + amount), around: point)
    }

    /// With zoom turned off, always the true size.
    private func setZoom(_ scale: CGFloat) {
        let scale = allowsZoom ? min(max(scale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound) : 1
        let content = scrollView.contentSize
        fitExtent(screen: CGSize(width: content.width / scale, height: content.height / scale))
        scrollView.magnification = scale
        magnified()
    }

    /// Show everything on the canvas, with a margin, and no closer than its
    /// true size. With zoom turned off, only scroll to its top left.
    func zoomToFit() {
        guard let all = contentBounds()?.insetBy(dx: -Self.fitMargin, dy: -Self.fitMargin) else {
            setZoom(1)
            center(on: .zero)
            return
        }
        guard allowsZoom else {
            keep(CGPoint(x: all.minX, y: all.minY), at: .zero)
            return
        }
        let content = scrollView.contentSize
        guard content.width > 1, content.height > 1 else { return }
        setZoom(min(content.width / all.width, content.height / all.height, 1))
        center(on: CGPoint(x: all.midX, y: all.midY))
    }
}
