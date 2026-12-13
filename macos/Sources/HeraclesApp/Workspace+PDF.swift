import AppKit
import HeraclesCore
import UniformTypeIdentifiers

/// Why a PDF did not come in, in words to follow its name.
struct ImportRefusal: Error, Equatable, Sendable {
    var words: String
}

// PDFs in a window: bringing them in.
//
// A PDF is the one kind of file that is not imported in the call that asks
// for it. Reading the text of a thousand pages takes a second or more, and
// copying a large file as long again, so both are done off the main thread
// and the note appears when it is whole.
extension Workspace {
    static func isPDF(_ file: URL) -> Bool { file.pathExtension.lowercased() == "pdf" }

    /// Import PDFs and show the last one. They go inside `parentID`, before
    /// `siblingID` when one is given and otherwise at the end. With no
    /// parent given they go where a new note would. Returns when every one
    /// has come in or been refused.
    @discardableResult
    public func importPDFs(
        _ files: [URL], into parentID: String?, before siblingID: String?, alreadyRefused: [String] = []
    ) async -> [Note] {
        let parent = parentID ?? parentForNewNotes
        for file in files { model.beginImporting(file.lastPathComponent) }
        return await bringIn(files, into: parent, before: siblingID, alreadyRefused: alreadyRefused)
    }

    /// Start importing PDFs, and return at once. The foot of the sidebar
    /// names them from this moment.
    func startImporting(_ files: [URL], into parent: String?, before siblingID: String?, alreadyRefused: [String]) {
        for file in files { model.beginImporting(file.lastPathComponent) }
        imports.append(
            Task { [weak self] in
                _ = await self?.bringIn(files, into: parent, before: siblingID, alreadyRefused: alreadyRefused)
            })
    }

    /// Returns when no import that `importFiles` started is still running.
    public func importsFinished() async {
        while !imports.isEmpty {
            await imports.removeFirst().value
        }
    }

    /// Import files already named as coming in, one after another. What
    /// could not come in is said once, at the end, with whatever of the
    /// other kinds of file could not either.
    private func bringIn(_ files: [URL], into parent: String?, before siblingID: String?, alreadyRefused: [String]) async -> [Note] {
        let store = model.store
        var imported: [Note] = []
        var refused = alreadyRefused
        for file in files {
            let outcome = await Task.detached(priority: .userInitiated) {
                Workspace.importPDF(file, into: parent, store: store)
            }.value
            model.endImporting(file.lastPathComponent)
            switch outcome {
            case .success(let note):
                imported.append(note)
                // The write was made on another thread, and word of it is
                // still on its way here.
                model.reloadLibrary()
                // Each goes before the same neighbour, so they stay in order.
                if let siblingID { model.move(note.id, to: note.parentId, before: siblingID) }
            case .failure(let refusal):
                refused.append("\(file.lastPathComponent) (\(refusal.words))")
            }
        }
        if let last = imported.last {
            tree.open(last.id)
        }
        if !refused.isEmpty {
            model.lastError = "Could not import " + refused.joined(separator: "; ")
        }
        return imported
    }

    /// Read one PDF's text and hand it to the core with the file. Called
    /// off the main thread.
    nonisolated static func importPDF(_ file: URL, into parent: String?, store: Store) -> Result<Note, ImportRefusal> {
        guard let reading = PDFReader.read(file) else {
            return .failure(ImportRefusal(words: "could not be opened as a PDF"))
        }
        do {
            let text = PdfText(pages: reading.pages, copyable: reading.copyable)
            return .success(try store.importPdf(path: file.path, parentId: parent, text: text))
        } catch {
            return .failure(ImportRefusal(words: AppModel.words(for: error)))
        }
    }
}

// PDFs in a window: what is done with the one that is open.
extension Workspace {
    private func file(of note: Note) -> NoteFile? {
        guard note.kind == .pdf else { return nil }
        return (try? model.store.noteFile(noteId: note.id)) ?? nil
    }

    /// Whether a page can be made of a note's text: it is a PDF out of the
    /// trash, it has text, and it lets its text be copied.
    public func canMakePage(of note: Note) -> Bool {
        guard !note.trashed, let file = file(of: note) else { return false }
        return file.copyable && file.hasText
    }

    public var canMakePageOfActivePDF: Bool {
        activeNote.map(canMakePage(of:)) ?? false
    }

    /// Whether the open note can be written out as Markdown. A PDF that
    /// forbids copying cannot: that would be its text, copied.
    public var canExportMarkdown: Bool {
        guard let note = activeNote else { return false }
        return note.kind != .pdf || file(of: note)?.copyable == true
    }

    /// Make an ordinary page of a PDF's text, right after it, and show it
    /// in the focused pane.
    @discardableResult
    public func makePage(of note: Note) -> Note? {
        guard note.kind == .pdf, let page = model.attempt({ try model.store.pageFromPdf(noteId: note.id) }) else { return nil }
        tree.open(page.id)
        return page
    }

    @discardableResult
    public func makePageOfActivePDF() -> Note? {
        activeNote.flatMap(makePage(of:))
    }

    /// Copy the open PDF out of the library, as the file it was.
    @discardableResult
    public func exportActivePDF(to destination: URL) -> Bool {
        guard let note = activeNote, note.kind == .pdf else { return false }
        return model.attempt { try model.store.exportNoteFile(noteId: note.id, destination: destination.path) } != nil
    }

    public func choosePDFExportDestination() {
        guard let note = activeNote, note.kind == .pdf else { return }
        let panel = NSSavePanel()
        panel.title = "Export PDF"
        panel.nameFieldStringValue = "\(note.displayTitle).pdf"
        panel.allowedContentTypes = [.pdf]
        if panel.runModal() == .OK, let destination = panel.url {
            exportActivePDF(to: destination)
        }
    }

    /// Put the keyboard in the Find field of the PDF in the focused pane.
    public func findInPDF() {
        guard activeNote?.kind == .pdf else { return }
        pdfFindRequests += 1
    }
}
