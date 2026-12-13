import Foundation
import PDFKit

/// What was read from a PDF that is being imported, for the core to keep
/// with the file. The core reads no PDF: the system has a reader, and this
/// is what it found.
struct PDFReading: Equatable, Sendable {
    /// The text of each page, in order, a line of the page to a line. A
    /// page with no text is an empty string, so that the pages keep their
    /// numbers.
    var pages: [String]
    /// Whether the PDF lets its text be copied out of it.
    var copyable: Bool
    /// True when it wants a password to open. Then there is no text: what
    /// is behind the lock is not written into the library.
    var locked: Bool
}

/// Reads a PDF's text with PDFKit.
enum PDFReader {
    /// The most text read from one PDF. The core keeps no more.
    static let textLimit = 16 * 1024 * 1024

    /// The text of the PDF in `file`, or `nil` when PDFKit cannot open it.
    /// Safe to call off the main thread, which is where a long PDF is read.
    static func read(_ file: URL, textLimit: Int = textLimit) -> PDFReading? {
        guard let document = PDFDocument(url: file) else { return nil }
        if document.isLocked {
            return PDFReading(pages: [], copyable: false, locked: true)
        }
        var pages: [String] = []
        var read = 0
        for index in 0..<document.pageCount where read < textLimit {
            let text = document.page(at: index)?.string ?? ""
            read += text.utf8.count
            pages.append(text)
        }
        return PDFReading(pages: pages, copyable: document.allowsCopying, locked: false)
    }
}
