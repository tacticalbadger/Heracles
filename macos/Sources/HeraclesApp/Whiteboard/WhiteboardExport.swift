import AppKit
import UniformTypeIdentifiers

/// What a board is exported as.
enum BoardExport: Equatable, Sendable {
    case pdf, png

    var fileExtension: String { self == .pdf ? "pdf" : "png" }
    var contentType: UTType { self == .pdf ? .pdf : .png }
}

// A board written out: everything on it with a margin round it, as it
// looks, without what is only the screen's (the selection, the dots).
extension WhiteboardController {
    /// What is exported: everything on the board and a margin. `nil` for a
    /// board with nothing on it.
    private func exportRect(margin: CGFloat) -> CGRect? {
        document.bounds(layout)?.insetBy(dx: -margin, dy: -margin).integral
    }

    /// Draw the board with nothing of the screen's on it.
    private func exporting<T>(_ draw: () -> T) -> T {
        let overlayWasHidden = overlay.isHidden
        overlay.isHidden = true
        canvas.isExporting = true
        defer {
            overlay.isHidden = overlayWasHidden
            canvas.isExporting = false
            canvas.needsDisplay = true
        }
        return draw()
    }

    /// The board as one page of PDF. Its text is text.
    func pdfData(margin: CGFloat = 40) -> Data? {
        guard let rect = exportRect(margin: margin) else { return nil }
        return exporting { canvas.dataWithPDF(inside: rect) }
    }

    /// The board as a picture, `scale` pixels to a point, and smaller than
    /// that if it would be more than `limit` pixels on a side.
    func pngData(margin: CGFloat = 40, scale: CGFloat = 2, limit: CGFloat = 8_000) -> Data? {
        guard let rect = exportRect(margin: margin) else { return nil }
        let scale = min(scale, limit / max(rect.width, rect.height))
        let width = max(Int((rect.width * scale).rounded()), 1)
        let height = max(Int((rect.height * scale).rounded()), 1)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        // So many pixels for that many points: the view is drawn to fit.
        bitmap.size = rect.size
        exporting { canvas.cacheDisplay(in: rect, to: bitmap) }
        return bitmap.representation(using: .png, properties: [:])
    }
}

// Exporting the board that is open in the window.
extension Workspace {
    /// Write the whiteboard in the pane with the keyboard to a file. False
    /// when that pane shows none, or the board has nothing on it.
    @discardableResult
    func exportActiveWhiteboard(as kind: BoardExport, to destination: URL) -> Bool {
        guard let board = focusedBoard else { return false }
        guard let data = kind == .pdf ? board.pdfData() : board.pngData() else { return false }
        return model.attempt { try data.write(to: destination, options: .atomic) } != nil
    }

    func chooseWhiteboardExportDestination(_ kind: BoardExport) {
        guard let note = activeNote, focusedBoard?.canPerform(kind == .pdf ? .exportPDF : .exportPNG) == true else { return }
        let panel = NSSavePanel()
        panel.title = kind == .pdf ? "Export Whiteboard as PDF" : "Export Whiteboard as PNG"
        panel.nameFieldStringValue = "\(note.displayTitle).\(kind.fileExtension)"
        panel.allowedContentTypes = [kind.contentType]
        if panel.runModal() == .OK, let destination = panel.url {
            exportActiveWhiteboard(as: kind, to: destination)
        }
    }
}
