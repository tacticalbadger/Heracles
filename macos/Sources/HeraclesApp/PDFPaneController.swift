import AppKit
import Observation
import PDFKit

/// Where a reader is in a PDF: the page, and how far it is zoomed. `scale`
/// is `nil` while the pages are fitted to the pane's width.
struct PDFPlace: Equatable, Sendable {
    var pageIndex: Int
    var scale: CGFloat?
}

/// Holds the PDF view and its thumbnails side by side, and says when a
/// click lands in either, so that the pane they are in takes the keyboard.
final class PDFPaneView: NSView {
    static let thumbnailsWidth: CGFloat = 132

    var onClick: () -> Void = {}
    /// Whose view this is, for the checks that find a PDF's pane in a
    /// window and have no other way to what it shows.
    weak var controller: PDFPaneController?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        // A mouse-down is routed by asking what is under it. That is the
        // one moment a click in a view of the system's can be heard of.
        if hit != nil, NSApp.currentEvent?.type == .leftMouseDown { onClick() }
        return hit
    }
}

/// A PDF in a pane: PDFKit's own view of its pages, the thumbnails beside
/// it, and what the bar above them does.
///
/// The view is the system's, which is what Preview is made of: it scrolls,
/// zooms, selects and copies by itself. What is here is the part that is
/// the app's: which page, how far zoomed, finding a word, and which links
/// are followed.
@MainActor
@Observable
final class PDFPaneController: NSObject {
    @ObservationIgnored let view = PDFPaneView()
    @ObservationIgnored let pdfView = PDFView()
    @ObservationIgnored let thumbnails = PDFThumbnailView()

    /// How many pages there are to go to. None while the PDF is locked.
    private(set) var pageCount = 0
    /// The page the reader is on, from 0.
    private(set) var pageIndex = 0
    /// The PDF wants a password. The view asks for it itself.
    private(set) var isLocked = false
    /// There is no file to show, or it is not one PDFKit can open.
    private(set) var isMissing = false
    /// The word last looked for is nowhere in the PDF.
    private(set) var notFound = false
    private var fitsWidth = true

    var thumbnailsShown = false {
        didSet { layoutViews() }
    }

    /// The word to find. Typing clears what the last search said.
    var findText = "" {
        didSet { if findText != oldValue { notFound = false } }
    }

    /// Opens a link the reader clicked. Replaced in tests.
    @ObservationIgnored var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Told the place each time it changes, for whoever keeps it.
    @ObservationIgnored var onPlace: (PDFPlace) -> Void = { _ in }
    /// A click landed in the PDF or its thumbnails.
    @ObservationIgnored var onClick: () -> Void = {}

    override init() {
        super.init()
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.autoScales = true
        pdfView.delegate = self
        thumbnails.pdfView = pdfView
        thumbnails.thumbnailSize = NSSize(width: 84, height: 108)
        thumbnails.backgroundColor = .clear
        view.addSubview(thumbnails)
        view.addSubview(pdfView)
        view.postsFrameChangedNotifications = true
        view.onClick = { [weak self] in self?.onClick() }
        view.controller = self
        layoutViews()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(placeChanged), name: .PDFViewPageChanged, object: pdfView)
        center.addObserver(self, selector: #selector(placeChanged), name: .PDFViewScaleChanged, object: pdfView)
        center.addObserver(self, selector: #selector(unlocked(_:)), name: .PDFDocumentDidUnlock, object: nil)
        center.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: view)
    }

    // MARK: Showing a file

    /// Show the PDF in `file`, from its first page and fitted to the width.
    func show(_ file: URL?) {
        let document = file.flatMap { PDFDocument(url: $0) }
        pdfView.document = document
        isMissing = document == nil
        notFound = false
        fitsWidth = true
        // For a pinch, which the view answers by itself. It goes back to
        // limits of its own when it is given a document, and setting them
        // stops it fitting the width, so that is asked for after.
        pdfView.minScaleFactor = Self.scales.lowerBound
        pdfView.maxScaleFactor = Self.scales.upperBound
        pdfView.autoScales = true
        read()
    }

    /// Take what the view now says of the document and of the place in it.
    private func read() {
        let document = pdfView.document
        isLocked = document?.isLocked ?? false
        // A locked PDF can say how many pages it has. None can be gone to.
        pageCount = isLocked ? 0 : document?.pageCount ?? 0
        let current = pdfView.currentPage.flatMap { page in document?.index(for: page) } ?? 0
        pageIndex = pageCount == 0 ? 0 : min(max(current, 0), pageCount - 1)
    }

    private var canBeRead: Bool { pageCount > 0 && !isLocked }

    @objc private func placeChanged() {
        read()
        onPlace(place)
    }

    @objc private func unlocked(_ notification: Notification) {
        guard let document = pdfView.document, notification.object as? PDFDocument === document else { return }
        read()
    }

    @objc private func resized() {
        layoutViews()
    }

    private func layoutViews() {
        let bounds = view.bounds
        let strip = thumbnailsShown ? min(PDFPaneView.thumbnailsWidth, bounds.width / 2) : 0
        thumbnails.isHidden = !thumbnailsShown
        thumbnails.frame = NSRect(x: 0, y: 0, width: strip, height: bounds.height)
        pdfView.frame = NSRect(x: strip, y: 0, width: bounds.width - strip, height: bounds.height)
    }

    // MARK: The page

    /// Go to the page whose number was typed, from 1. A number past either
    /// end goes to that end, and what is not a number changes nothing.
    func goToPage(_ typed: String) {
        guard canBeRead, let number = Int(typed.trimmingCharacters(in: .whitespaces)) else { return }
        // Held to the pages there are before anything is done with it: the
        // smallest number there is has nothing one less than it.
        go(toPageAt: min(max(number, 1), pageCount) - 1)
    }

    private func go(toPageAt index: Int) {
        guard canBeRead, let document = pdfView.document else { return }
        let index = min(max(index, 0), pageCount - 1)
        guard let page = document.page(at: index) else { return }
        pdfView.go(to: page)
        pageIndex = index
        onPlace(place)
    }

    // MARK: Zoom

    private static let zoomStep: CGFloat = 1.25
    /// From a tenth of the page's size to eight times it.
    static let scales: ClosedRange<CGFloat> = 0.1...8

    func zoomIn() { zoom(by: Self.zoomStep) }

    func zoomOut() { zoom(by: 1 / Self.zoomStep) }

    private func zoom(by factor: CGFloat) {
        guard canBeRead else { return }
        setScale(pdfView.scaleFactor * factor)
    }

    private func setScale(_ scale: CGFloat) {
        pdfView.autoScales = false
        pdfView.scaleFactor = min(max(scale, Self.scales.lowerBound), Self.scales.upperBound)
        fitsWidth = false
        onPlace(place)
    }

    /// Back to as wide as the pane, and following it as it is resized.
    func fitWidth() {
        pdfView.autoScales = true
        fitsWidth = true
        onPlace(place)
    }

    // MARK: The place

    var place: PDFPlace {
        PDFPlace(pageIndex: pageIndex, scale: fitsWidth ? nil : pdfView.scaleFactor)
    }

    /// Put the reader back where they were. A page past the end of this
    /// PDF is its last.
    func restore(_ place: PDFPlace) {
        if let scale = place.scale, canBeRead {
            setScale(scale)
        } else {
            fitWidth()
        }
        go(toPageAt: place.pageIndex)
    }

    // MARK: Find

    /// Go to the next place the word is, or the one before, and round from
    /// one end of the PDF to the other. Capitals are not told from small
    /// letters. A word that is nowhere is said, and the reader stays put.
    func find(backwards: Bool = false) {
        let word = findText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canBeRead, !word.isEmpty, let document = pdfView.document else { return }
        var options: NSString.CompareOptions = [.caseInsensitive]
        if backwards { options.insert(.backwards) }
        let found =
            document.findString(word, fromSelection: pdfView.currentSelection, withOptions: options)
            ?? document.findString(word, fromSelection: nil, withOptions: options)
        guard let found else {
            notFound = true
            return
        }
        notFound = false
        // To its page first when that is another one, so that the page the
        // bar names is the page the word is on.
        if let page = found.pages.first, document.index(for: page) != pageIndex {
            pdfView.go(to: page)
            pageIndex = document.index(for: page)
        }
        pdfView.setCurrentSelection(found, animate: true)
        pdfView.go(to: found)
        onPlace(place)
    }

    // MARK: Links

    /// Whether a link in a PDF is followed: one to the web or to a mail
    /// address, as in a note, and nothing else. A PDF can hold any address
    /// at all.
    nonisolated static func mayOpen(_ url: URL) -> Bool {
        NavigationPolicy.decide(url) == .openExternally
    }
}

extension PDFPaneController: @preconcurrency PDFViewDelegate {
    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        if Self.mayOpen(url) { openURL(url) }
    }

    /// A link to another file on the disk. It is not opened.
    func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {}

    /// A link that prints. It does not.
    func pdfViewPerformPrint(_ sender: PDFView) {}
}
