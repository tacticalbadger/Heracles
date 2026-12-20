import AppKit
import HeraclesCore
import UniformTypeIdentifiers

/// What a map is exported as, from the File menu. Markdown is not here: a
/// map goes out as Markdown by the same item a page does.
enum MapExport: Equatable, Sendable {
    case pdf, png, opml

    var fileExtension: String {
        switch self {
        case .pdf: "pdf"
        case .png: "png"
        case .opml: "opml"
        }
    }

    var contentType: UTType {
        switch self {
        case .pdf: .pdf
        case .png: .png
        case .opml: UTType(filenameExtension: "opml") ?? .xml
        }
    }

    /// The command of the map's that asks for it.
    var command: MapCommand {
        switch self {
        case .pdf: .exportPDF
        case .png: .exportPNG
        case .opml: .exportOPML
        }
    }

    /// The save panel's title.
    var title: String {
        switch self {
        case .pdf: "Export Mind Map as PDF"
        case .png: "Export Mind Map as PNG"
        case .opml: "Export Mind Map as OPML"
        }
    }
}

// A map written out: the whole map as a map, as it looks, with a margin
// round it, whatever the pane shows. It is laid out and drawn apart from
// the pane, straight into the PDF or the picture, so that the pane's
// layout, selection, scroll and zoom are never changed and nothing flickers.
extension MindMapController {
    /// The whole map laid out as a map, and the page that holds it: its
    /// bounds and the margin. Folded branches stay folded.
    private func exportLayout(margin: CGFloat) -> (layout: MapLayout, boxes: [String: TopicBox], page: CGRect)? {
        var made = makeLayout(root: nil, outlineWidth: nil)
        // A topic is measured by its picture: one that came only now is
        // laid out again at its size. One that has not come is the grey
        // stand-in, as on the screen.
        if askForPictures(made.pictures) { made = makeLayout(root: nil, outlineWidth: nil) }
        guard let bounds = made.layout.bounds, !bounds.isEmpty else { return nil }
        return (made.layout, made.boxes, bounds.insetBy(dx: -margin, dy: -margin).integral)
    }

    /// Draw the map into a context whose coordinates are the layout's, the
    /// way up the canvas has them.
    private func drawForExport(_ layout: MapLayout, _ boxes: [String: TopicBox], page: CGRect, in context: CGContext,
                               appearance: NSAppearance, paper: Bool) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        appearance.performAsCurrentDrawingAppearance {
            if paper {
                WhiteboardCanvasView.paper.setFill()
                page.fill()
            }
            MapDrawing(exporting: self, layout: layout, boxes: boxes, dirty: page).draw()
        }
    }

    /// The map as one page of PDF. Its titles are text. It has no paper of
    /// its own, for it is to be printed, and so it is drawn in the light
    /// appearance whatever the Mac's: dark text on whatever it is printed on.
    func pdfData(margin: CGFloat = 40) -> Data? {
        guard let (layout, boxes, page) = exportLayout(margin: margin) else { return nil }
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: page.size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil),
            let light = NSAppearance(named: .aqua)
        else { return nil }
        context.beginPDFPage(nil)
        // PDF counts up from the bottom; the layout down from the top.
        context.translateBy(x: 0, y: page.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -page.minX, y: -page.minY)
        drawForExport(layout, boxes, page: page, in: context, appearance: light, paper: false)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    /// The map as a picture, `scale` pixels to a point, and smaller than
    /// that if it would be more than `limit` pixels on a side. It is on the
    /// canvas's paper, in the canvas's appearance, as a whiteboard's picture
    /// is.
    func pngData(margin: CGFloat = 40, scale: CGFloat = 2, limit: CGFloat = 8_000) -> Data? {
        guard let (layout, boxes, page) = exportLayout(margin: margin) else { return nil }
        let scale = min(scale, limit / max(page.width, page.height))
        let width = max(Int((page.width * scale).rounded()), 1)
        let height = max(Int((page.height * scale).rounded()), 1)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
        else { return nil }
        // So many pixels for that many points, the right way up.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / page.width, y: -CGFloat(height) / page.height)
        context.translateBy(x: -page.minX, y: -page.minY)
        drawForExport(layout, boxes, page: page, in: context, appearance: canvas.effectiveAppearance, paper: true)
        context.flush()
        return bitmap.representation(using: .png, properties: [:])
    }
}

// Exporting the map that is open in the window.
extension Workspace {
    /// Write the mind map in the pane with the keyboard to a file: every
    /// view of it hands over what it holds first, so that a title being
    /// typed is in what is written. False when that pane shows no map, or
    /// the file could not be written, which is said as other failures are.
    @discardableResult
    func exportActiveMindMap(as kind: MapExport, to destination: URL) -> Bool {
        guard let map = focusedMap, let note = activeNote, map.canPerform(kind.command) else { return false }
        settleMapViews(of: note.id)
        switch kind {
        case .pdf, .png:
            guard let data = kind == .pdf ? map.pdfData() : map.pngData() else {
                model.lastError = "Could not draw the mind map to export it"
                return false
            }
            return model.attempt { try data.write(to: destination, options: .atomic) } != nil
        case .opml:
            return model.attempt { try model.store.exportOpml(noteId: note.id, destination: destination.path) } != nil
        }
    }

    func chooseMindMapExportDestination(_ kind: MapExport) {
        guard let note = activeNote, focusedMap?.canPerform(kind.command) == true else { return }
        let panel = NSSavePanel()
        panel.title = kind.title
        panel.nameFieldStringValue = "\(note.displayTitle).\(kind.fileExtension)"
        panel.allowedContentTypes = [kind.contentType]
        if panel.runModal() == .OK, let destination = panel.url {
            exportActiveMindMap(as: kind, to: destination)
        }
    }
}
