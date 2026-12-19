import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// A canvas with nothing of its own: the viewport is all there is to it.
private final class PlainCanvas: NSView {
    override var isFlipped: Bool { true }
}

/// A viewport on a plain canvas, in a window off the screen, with what is
/// on the canvas set by the test.
@MainActor
private final class ViewportHarness {
    let canvas = PlainCanvas()
    let viewport: CanvasViewport
    let window: NSWindow
    var content: CGRect?
    var moves = 0

    init(content: CGRect? = nil, width: CGFloat = 900, height: CGFloat = 700) {
        _ = NSApplication.shared
        self.content = content
        viewport = CanvasViewport(canvas: canvas)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        viewport.contentBounds = { [unowned self] in self.content }
        viewport.moved = { [unowned self] in self.moves += 1 }
        window.contentView = viewport.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        viewport.placeFresh()
    }

    var visible: CGRect { viewport.visible }
}

private func near(_ a: CGFloat, _ b: CGFloat, within: CGFloat = 1) -> Bool { abs(a - b) <= within }

@MainActor
struct CanvasViewportTests {
    @Test func itFitsWhatIsOnItNoCloserThanTrueSize() {
        let wide = ViewportHarness(content: CGRect(x: 0, y: 0, width: 3_000, height: 400))
        #expect(wide.viewport.zoom < 1)
        #expect(wide.visible.contains(CGRect(x: 0, y: 0, width: 3_000, height: 400)), "\(wide.visible)")

        let small = ViewportHarness(content: CGRect(x: 100, y: 100, width: 200, height: 100))
        #expect(small.viewport.zoom == 1, "no closer than true size")
        #expect(small.visible.contains(CGRect(x: 100, y: 100, width: 200, height: 100)))
        #expect(near(small.visible.midX, 200) && near(small.visible.midY, 150), "and in the middle: \(small.visible)")

        let empty = ViewportHarness()
        #expect(empty.viewport.zoom == 1)
        #expect(near(empty.visible.midX, 0, within: 2) && near(empty.visible.midY, 0, within: 2), "its origin in the middle: \(empty.visible)")
    }

    @Test func zoomKeepsThePointUnderItStill() {
        let harness = ViewportHarness()
        let point = CGPoint(x: harness.visible.minX + 200, y: harness.visible.minY + 150)
        let before = CGSize(width: point.x - harness.visible.minX, height: point.y - harness.visible.minY)
        harness.viewport.zoom(to: 2, around: point)
        #expect(harness.viewport.zoom == 2)
        #expect(harness.viewport.scrollView.magnification == 2)
        // The same place in the pane: half as far from the top left, in the canvas's points.
        #expect(near((point.x - harness.visible.minX) * 2, before.width) && near((point.y - harness.visible.minY) * 2, before.height))

        harness.viewport.scrollZoom(by: -0.5, at: point)
        #expect(harness.viewport.zoom == 1)
        #expect(near(point.x - harness.visible.minX, before.width) && near(point.y - harness.visible.minY, before.height))

        for _ in 0..<40 { harness.viewport.zoomIn() }
        #expect(harness.viewport.zoom == CanvasViewport.zoomRange.upperBound)
        harness.viewport.actualSize()
        #expect(harness.viewport.zoom == 1)
    }

    @Test func showScrollsOnlyAsFarAsItMust() {
        let harness = ViewportHarness()
        let start = harness.visible

        harness.viewport.show(CGRect(x: start.minX + 10, y: start.minY + 10, width: 50, height: 50))
        #expect(harness.visible == start, "a rect already in view moves nothing")

        // Off to the right and below: it ends at the far edges.
        let right = CGRect(x: start.maxX + 100, y: start.maxY + 40, width: 80, height: 60)
        harness.viewport.show(right)
        #expect(near(harness.visible.maxX, right.maxX) && near(harness.visible.maxY, right.maxY), "\(harness.visible)")

        // Off to the left and above: it ends at the near edges.
        let left = CGRect(x: harness.visible.minX - 500, y: harness.visible.minY - 300, width: 80, height: 60)
        harness.viewport.show(left)
        #expect(near(harness.visible.minX, left.minX) && near(harness.visible.minY, left.minY), "\(harness.visible)")

        // Bigger than the view: its top left comes into view.
        let big = CGRect(x: 5_000, y: 4_000, width: 3_000, height: 3_000)
        harness.viewport.show(big)
        #expect(near(harness.visible.minX, big.minX) && near(harness.visible.minY, big.minY), "\(harness.visible)")
    }

    @Test func keepPutsAPointWhereItIsAsked() {
        let harness = ViewportHarness()
        harness.viewport.keep(CGPoint(x: 2_500, y: -1_800), at: CGPoint(x: 120, y: 80))
        #expect(near(harness.visible.minX, 2_380) && near(harness.visible.minY, -1_880), "\(harness.visible)")

        harness.viewport.zoom(to: 2, around: nil)
        harness.viewport.keep(CGPoint(x: 300, y: 300), at: CGPoint(x: 100, y: 50))
        // At twice the size, 100 points of the pane are 50 of the canvas.
        #expect(near(harness.visible.minX, 250) && near(harness.visible.minY, 275), "\(harness.visible)")
    }

    @Test func withZoomOffItStaysAtTrueSize() {
        let harness = ViewportHarness(content: CGRect(x: 0, y: 0, width: 3_000, height: 2_000))
        #expect(harness.viewport.zoom < 1)
        harness.viewport.allowsZoom = false
        #expect(harness.viewport.zoom == 1)
        #expect(harness.viewport.scrollView.magnification == 1)
        #expect(!harness.viewport.scrollView.allowsMagnification)

        harness.viewport.zoomIn()
        harness.viewport.zoomOut()
        harness.viewport.zoom(to: 3, around: .zero)
        harness.viewport.scrollZoom(by: 0.5, at: .zero)
        #expect(harness.viewport.zoom == 1)
        #expect(harness.viewport.scrollView.magnification == 1)

        harness.viewport.pan(by: CGSize(width: 4_000, height: 3_000))
        harness.viewport.zoomToFit()
        #expect(harness.viewport.zoom == 1)
        // Fitting only scrolls to the top left of what is on the canvas, with its margin.
        let margin = CanvasViewport.fitMargin
        #expect(near(harness.visible.minX, -margin) && near(harness.visible.minY, -margin), "\(harness.visible)")

        harness.viewport.allowsZoom = true
        #expect(harness.viewport.scrollView.allowsMagnification)
        harness.viewport.zoomIn()
        #expect(harness.viewport.zoom == 1.25)
    }

    @Test func thereIsAlwaysAScreenMoreToScrollInto() {
        let harness = ViewportHarness(content: CGRect(x: 0, y: 0, width: 400, height: 300))
        func screenMoreEverywhere() -> Bool {
            let screen = harness.viewport.scrollView.contentView.bounds.size
            let room = harness.canvas.bounds
            return room.contains(harness.visible.insetBy(dx: -screen.width + 1, dy: -screen.height + 1))
        }
        #expect(screenMoreEverywhere(), "\(harness.canvas.bounds) round \(harness.visible)")
        var extents: [CGRect] = []
        harness.viewport.extentChanged = { extents.append($0) }
        harness.viewport.pan(by: CGSize(width: 5_000, height: -4_000))
        #expect(screenMoreEverywhere(), "\(harness.canvas.bounds) round \(harness.visible)")
        #expect(extents.last == harness.canvas.bounds, "the owner is told of the new room")
        harness.viewport.zoom(to: 0.1, around: nil)
        #expect(screenMoreEverywhere(), "\(harness.canvas.bounds) round \(harness.visible)")
        harness.viewport.center(on: CGPoint(x: -20_000, y: 9_000))
        #expect(screenMoreEverywhere(), "\(harness.canvas.bounds) round \(harness.visible)")
        #expect(harness.canvas.bounds.contains(CGRect(x: 0, y: 0, width: 400, height: 300)), "what is on it keeps its room")
    }

    @Test func movedIsToldOfAScrollAndOfAZoom() {
        let harness = ViewportHarness()
        harness.moves = 0
        harness.viewport.pan(by: CGSize(width: 30, height: 20))
        #expect(harness.moves > 0, "a scroll")
        harness.moves = 0
        // As a trackpad scrolls: the clip view is moved by itself.
        let clip = harness.viewport.scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX + 40, y: clip.bounds.minY))
        #expect(harness.moves > 0, "a live scroll")
        harness.moves = 0
        harness.viewport.zoomIn()
        #expect(harness.moves > 0, "a zoom")
        harness.moves = 0
        // As a pinch magnifies: the scroll view's magnification is set by itself.
        harness.viewport.scrollView.magnification = 0.7
        #expect(harness.moves > 0, "a live magnification")
    }
}
