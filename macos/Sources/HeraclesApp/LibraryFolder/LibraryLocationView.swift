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

    let sync: LibraryFolderSync
    @Environment(\.dismiss) private var dismiss
    /// True when the last folder chosen could not be used, and an empty one is asked for.
    @State private var asksForAnEmptyFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Self.heading).font(.title2.bold())
            if sync.isAsking {
                asking
            } else {
                location
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    // MARK: Where the library is kept

    @ViewBuilder private var location: some View {
        path(sync.folder?.path ?? Self.onThisMacOnly)
        if sync.folder != nil || sync.state != .off {
            Text(sync.line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if sync.madeInside != nil {
            Text(Self.madeInsideSays).fixedSize(horizontal: false, vertical: true)
        }
        if let setAside = sync.setAside {
            Text(Self.setAsideSays)
            path(setAside.path).font(.caption.monospaced())
        }
        if asksForAnEmptyFolder {
            Text(Self.needsAnEmptyFolder).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            Group {
                Button("Choose Folder…", action: chooseFolder)
                if let folder = sync.folder {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    Button("Stop Using This Folder") {
                        asksForAnEmptyFolder = false
                        sync.stop()
                    }
                }
            }
            .disabled(sync.isBusy)
            Spacer()
            // Always in reach: the sheet can be put away while the folder is slow.
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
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
            Text(sync.line).foregroundStyle(.secondary)
        }
        HStack {
            Button("Cancel") { answer(.cancel) }.keyboardShortcut(.cancelAction)
            Spacer()
            Button("Use That Library") { answer(.useThat) }
            Button("Add This Mac's Notes to It") { answer(.addMine) }.keyboardShortcut(.defaultAction)
        }
        .disabled(sync.isBusy)
    }

    // MARK: Doing

    /// A path, cut short in the middle, and selectable.
    private func path(_ text: String) -> some View {
        Text(text).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
    }

    private func answer(_ answer: LibraryFolderSync.Answer) {
        Task { await sync.answer(answer) }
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
                asksForAnEmptyFolder = false
                let choice = await sync.choose(folder)
                asksForAnEmptyFolder = choice == .needsAnEmptyFolder
            }
        }
    }
}
