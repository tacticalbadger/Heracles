import AppKit
import SwiftUI

/// File ▸ Library Location…: where the library is kept, how the folder
/// stands, and the choosing of one. When a folder holds another library it
/// asks the design's question instead.
///
/// The sheet never waits on the folder: choosing and answering run off the
/// main thread, and the buttons that start them are off meanwhile.
struct LibraryLocationView: View {
    static let heading = "Library Location"
    static let onThisMacOnly = "On this Mac only"
    static let madeInsideSays = "The library is kept in a folder named Heracles inside the one you chose."
    static let setAsideSays = "This Mac's notes were set aside at:"
    static let question = "This folder already holds a Heracles library."
    static let addMineSays = "Add This Mac's Notes to It keeps both sets of notes in one library. Nothing is lost."
    static let useThatSays = "Use That Library sets this Mac's notes aside in a file and replaces them with the folder's."
    static let needsAnEmptyFolder =
        "That folder holds other things, and so does the Heracles folder inside it. Choose an empty folder."
    static let cannotBeReached = "That folder can't be reached. Nothing was changed."
    static let couldNotBeDone = "That couldn't be done. The folder was left as it was."
    static let trialRun = "This is a trial run. It uses only the folder it was started with."
    static let looking = "Looking at the folder…"
    /// Done is never off, in the question as in the rest of the sheet: the
    /// sheet can always be put away while the folder is slow.
    static let doneIsAlwaysEnabled = true

    let sync: LibraryFolderSync
    @Environment(\.dismiss) private var dismiss
    /// What came of the last choice or answer, when it was not carried out.
    @State private var notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Self.heading).font(.title2.bold())
            // In a trial run the question is of its one folder.
            if sync.isAsking {
                asking
            } else {
                location
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { sync.sheetOpened() }
        .onDisappear { sync.sheetClosed() }
    }

    // MARK: Where the library is kept

    @ViewBuilder private var location: some View {
        path(sync.folder?.path ?? Self.onThisMacOnly)
        stateLine
        if sync.trial {
            Text(Self.trialRun).fixedSize(horizontal: false, vertical: true)
        }
        if sync.madeInside != nil {
            Text(Self.madeInsideSays).fixedSize(horizontal: false, vertical: true)
        }
        if let setAside = sync.setAside {
            Text(Self.setAsideSays)
            path(setAside.path).font(.caption.monospaced())
        }
        noticeLine
        HStack {
            Button("Choose Folder…", action: chooseFolder).disabled(!sync.canChoose)
            if let folder = sync.folder {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    .disabled(sync.isBusy)
                Button("Stop Using This Folder") {
                    notice = nil
                    sync.stop()
                }
                .disabled(!sync.canChoose)
            }
            Spacer()
            // Always in reach: the sheet can be put away while the folder is slow.
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(!Self.doneIsAlwaysEnabled)
        }
    }

    // MARK: The question

    @ViewBuilder private var asking: some View {
        if let folder = sync.pending?.folder ?? sync.folder {
            path(folder.path)
        }
        Text(Self.question).bold()
        Text(Self.addMineSays).fixedSize(horizontal: false, vertical: true)
        Text(Self.useThatSays).fixedSize(horizontal: false, vertical: true)
        if sync.isBusy {
            stateLine
        }
        noticeLine
        HStack {
            // Putting the sheet away while an answer runs neither stops nor
            // forgets it: the sidebar's line, and the sheet opened again, say
            // what is happening. Esc puts it away.
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(!Self.doneIsAlwaysEnabled)
            Button("Cancel") { answer(.cancel) }.disabled(!sync.canCancel)
            Spacer()
            Group {
                Button("Use That Library") { answer(.useThat) }
                Button("Add This Mac's Notes to It") { answer(.addMine) }.keyboardShortcut(.defaultAction)
            }
            .disabled(!sync.canAnswer)
        }
    }

    /// The state's line, or while a choice or an answer looks at the
    /// folder, a line that says so.
    @ViewBuilder private var stateLine: some View {
        if sync.isLooking {
            Text(Self.looking).foregroundStyle(.secondary)
        } else if sync.folder != nil || sync.state != .off {
            Text(sync.line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var noticeLine: some View {
        if let notice {
            Text(notice).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Doing

    /// A path, cut short in the middle, and selectable.
    private func path(_ text: String) -> some View {
        Text(text).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
    }

    private func answer(_ answer: LibraryFolderSync.Answer) {
        notice = nil
        Task { @MainActor in
            switch await sync.answer(answer) {
            case .done: notice = nil
            case .failed: notice = Self.couldNotBeDone
            case .chose(let choice): notice = Self.notice(for: choice)
            }
        }
    }

    /// What the sheet says of a choice that was not carried out, or nil.
    static func notice(for choice: FolderChoice) -> String? {
        switch choice {
        case .needsAnEmptyFolder: needsAnEmptyFolder
        case .cannotBeReached: cannotBeReached
        case .write, .join, .takeTheirs, .writeOver, .ask: nil
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.begin { response in
            guard response == .OK, let folder = panel.url else { return }
            Task { @MainActor in
                notice = nil
                // Nil when another choice or answer was already running: it says what came of it.
                guard let choice = await sync.choose(folder) else { return }
                notice = Self.notice(for: choice)
            }
        }
    }
}
