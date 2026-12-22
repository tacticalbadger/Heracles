import HeraclesCore
import SwiftUI

/// A PDF note in a pane: a bar, and under it the PDF's own pages in the
/// system's PDF view, with thumbnails down the left when asked for.
struct PDFNoteView: View {
    @Environment(AppModel.self) private var model
    let note: Note
    let workspace: Workspace
    let leafID: String
    @State private var controller = PDFPaneController()
    /// What is in the page field: the page the reader is on, until they type.
    @State private var pageText = ""
    /// Whether a page can be made of this PDF's text: asked of the library
    /// when the PDF is put up, not each time the bar is drawn.
    @State private var canMakePage = false
    @FocusState private var findFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            if controller.isMissing {
                ContentUnavailableView(controller.missingLine, systemImage: "doc.questionmark")
            } else {
                PDFPaneHolder(view: controller.view)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // On first showing, and when the pane shows another PDF.
        .task(id: note.id) { show() }
        .onChange(of: controller.pageIndex, initial: true) { showPageNumber() }
        .onChange(of: controller.pageCount) { showPageNumber() }
        // A file that came from the library folder after the pane was put up.
        .onChange(of: controller.isMissing) { canMakePage = workspace.canMakePage(of: note) }
        .onChange(of: findFocused) { if findFocused { workspace.tree.focus(leafID) } }
        .onChange(of: note.trashed) { canMakePage = workspace.canMakePage(of: note) }
        // Find in PDF, from the menu: the pane with the keyboard answers.
        .onChange(of: workspace.pdfFindRequests) {
            if workspace.tree.focusedLeafID == leafID, !controller.isLocked, !controller.isMissing { findFocused = true }
        }
    }

    private func show() {
        let noteID = note.id
        // Nobody is told the place while the PDF is put up: it would be
        // the first page, written over the place that was kept.
        controller.onPlace = { _ in }
        controller.onClick = { [workspace, leafID] in workspace.tree.focus(leafID) }
        controller.show(noteOf: noteID, in: model)
        if let place = workspace.pdfPlaces[noteID] { controller.restore(place) }
        controller.onPlace = { [workspace] place in workspace.pdfPlaces[noteID] = place }
        canMakePage = workspace.canMakePage(of: note)
        showPageNumber()
    }

    private func showPageNumber() {
        pageText = controller.pageCount == 0 ? "" : String(controller.pageIndex + 1)
    }

    // MARK: The bar

    private var bar: some View {
        HStack(spacing: 12) {
            Button("Thumbnails", systemImage: "sidebar.left") { controller.thumbnailsShown.toggle() }
                .help(controller.thumbnailsShown ? "Hide the thumbnails" : "Show the thumbnails")
            HStack(spacing: 4) {
                TextField("Page", text: $pageText)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48)
                    .onSubmit {
                        controller.goToPage(pageText)
                        showPageNumber()
                    }
                    .accessibilityLabel("Page")
                Text("of \(controller.pageCount)").foregroundStyle(.secondary).monospacedDigit()
            }
            ControlGroup {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { controller.zoomOut() }
                    .help("Zoom out")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { controller.zoomIn() }
                    .help("Zoom in")
                Button("Fit Width", systemImage: "arrow.left.and.right.square") { controller.fitWidth() }
                    .help("Fit the pages to the pane's width")
            }
            .fixedSize()
            Spacer(minLength: 12)
            // In this pane, whichever pane had the keyboard.
            Button("Make a Page of Its Text") {
                workspace.tree.focus(leafID)
                workspace.makePage(of: note)
            }
            .labelStyle(.titleOnly)
            .disabled(!canMakePage)
            .help("Make an ordinary page of this PDF's text, to edit")
            find
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 32)
        .padding(.vertical, 6)
        // Nothing to page through or find in until it is unlocked.
        .disabled(controller.isLocked || controller.isMissing)
    }

    private var find: some View {
        @Bindable var controller = controller
        return TextField("Find", text: $controller.findText)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 120, idealWidth: 180, maxWidth: 200)
            // Red while the word is nowhere in the PDF.
            .foregroundStyle(controller.notFound ? Color.red : Color.primary)
            .focused($findFocused)
            // Return for the next, Shift-Return for the one before.
            .onKeyPress(.return, phases: .down) { press in
                controller.find(backwards: press.modifiers.contains(.shift))
                return .handled
            }
            .help("Find in this PDF. Return for the next, Shift-Return for the one before.")
            .accessibilityLabel(controller.notFound ? "Find, not found" : "Find")
    }
}

/// Puts the controller's own view in the pane.
private struct PDFPaneHolder: NSViewRepresentable {
    let view: PDFPaneView

    func makeNSView(context: Context) -> PDFPaneView { view }

    func updateNSView(_ view: PDFPaneView, context: Context) {}
}
