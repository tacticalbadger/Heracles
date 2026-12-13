import AppKit
import Foundation
import HeraclesCore
import PDFKit
import SwiftUI
import Testing

@testable import HeraclesApp

/// The bar of a PDF's pane, pressed as a person presses it: the pane as a
/// window has it, in a window nobody sees, with keys put to its fields.
///
/// The pane's controller has tests of its own. This is the wiring between
/// the bar and the controller, which nothing else checks: the review of
/// the PDF branch found it unchecked, and wrote the first of these.
@MainActor
struct PDFBarTests {
    /// The panes as a window has them: read from the workspace each time
    /// it changes.
    private struct Panes: View {
        let workspace: Workspace
        var body: some View { PaneNodeView(node: workspace.tree.root, workspace: workspace) }
    }

    let directory: URL
    let model: AppModel
    let workspace: Workspace
    let files: SamplePDFFiles
    let window: NSWindow
    let host: NSView

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-pdf-bar-\(UUID().uuidString)")
        model = try AppModel(store: Store(dataDir: directory.appendingPathComponent("library").path))
        workspace = Workspace(model: model)
        files = try SamplePDFFiles()
        _ = NSApplication.shared
        let hosting = NSHostingView(rootView: Panes(workspace: workspace).environment(model).frame(width: 1_100, height: 700))
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        host = hosting
    }

    private func all<V: NSView>(_ type: V.Type) -> [V] {
        func find(in view: NSView) -> [V] { ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap(find) }
        return find(in: host)
    }

    /// Long, because every test that drives views takes its turn on the
    /// one main thread. It returns as soon as the thing is so.
    private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    /// The controller of the pane showing a PDF of this many pages.
    private func pane(pages: Int) async -> PDFPaneController? {
        var found: PDFPaneController?
        _ = await wait {
            found = all(PDFPaneView.self).compactMap(\.controller).first { $0.pageCount == pages }
            return found != nil
        }
        return found
    }

    private func field(_ placeholder: String) -> NSTextField? {
        all(NSTextField.self).first { $0.placeholderString == placeholder }
    }

    /// Put the keyboard in a field, replace what is in it, and press Return.
    private func type(_ text: String, in field: NSTextField, shift: Bool = false) {
        window.makeFirstResponder(field)
        if let editor = window.firstResponder as? NSTextView {
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
        }
    }

    /// Whether the keyboard is in this field: its editor is the window's
    /// first responder.
    private func hasKeyboard(_ field: NSTextField) -> Bool {
        (window.firstResponder as? NSTextView)?.delegate === field
    }

    /// Press Return in a field. The field is given the keyboard first if
    /// it does not have it: a key pressed elsewhere is another test.
    private func pressReturn(in field: NSTextField, shift: Bool = false) {
        if !hasKeyboard(field) { window.makeFirstResponder(field) }
        pressReturn(shift: shift)
    }

    private func pressReturn(shift: Bool = false) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false,
            keyCode: 36)!
        window.sendEvent(event)
    }

    @Test func theFindFieldFindsTheNextAndWithShiftTheOneBefore() async throws {
        _ = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        let controller = try #require(await pane(pages: 3), "the pane never showed the PDF")
        let find = try #require(field("Find"))

        type("morning", in: find)
        #expect(await wait { controller.findText == "morning" }, "what is typed in the field reaches the pane")
        pressReturn(in: find)
        #expect(await wait { !controller.isFinding && controller.pdfView.currentSelection != nil })
        #expect(controller.pageIndex == 0)
        pressReturn(in: find)
        #expect(await wait { controller.pageIndex == 1 }, "Return goes to the next")
        pressReturn(in: find, shift: true)
        #expect(await wait { controller.pageIndex == 0 }, "Shift-Return to the one before")
        #expect(controller.pdfView.currentSelection?.string?.lowercased() == "morning")
    }

    @Test func thePageFieldGoesToThePageTypedAndSaysWhereItIs() async throws {
        _ = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        let controller = try #require(await pane(pages: 3))
        let page = try #require(field("Page"))
        #expect(await wait { page.stringValue == "1" })

        type("3", in: page)
        pressReturn(in: page)
        #expect(await wait { controller.pageIndex == 2 })
        // Nonsense leaves the reader where they are, and the field says so.
        type("abc", in: page)
        pressReturn(in: page)
        #expect(await wait { page.stringValue == "3" })
        #expect(controller.pageIndex == 2)
    }

    @Test func thePlaceIsPutBackWhenThePaneComesBackToThePDF() async throws {
        let sheets = (1...30).map { ["Sheet \($0)", "Morning 07:40"] }
        let imported = await workspace.importPDFs([try files.write("Long.pdf", pages: sheets)], into: nil, before: nil)
        let pdf = try #require(imported.first)
        var controller = try #require(await pane(pages: 30))
        controller.goToPage("18")
        #expect(await wait { workspace.pdfPlaces[pdf.id]?.pageIndex == 17 }, "the window is told the place")

        // To a page in the same pane, and back.
        _ = try #require(workspace.createNote(.page))
        #expect(await wait { all(PDFPaneView.self).isEmpty })
        #expect(workspace.pdfPlaces[pdf.id]?.pageIndex == 17, "putting another note up does not lose it")
        workspace.open(pdf.id)
        controller = try #require(await pane(pages: 30))
        #expect(await wait { controller.pageIndex == 17 }, "and it is put back")

        // Straight from one PDF to another, where the same pane is used again.
        let other = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        let short = try #require(other.first)
        let shown = try #require(await pane(pages: 3))
        #expect(await wait { shown.pageIndex == 0 })
        #expect(workspace.pdfPlaces[pdf.id]?.pageIndex == 17, "the first PDF's place is not written over by the second's")
        #expect(workspace.pdfPlaces[short.id]?.pageIndex ?? 0 == 0)
    }
}
