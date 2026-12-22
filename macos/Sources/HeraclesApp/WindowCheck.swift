import AppKit
import Foundation
import HeraclesCore
import SwiftUI

/// A check of what only the running app has: its menu bar and its windows.
/// No unit test reaches those, and the self-test starts no app. Run by
/// `macos/window-check.sh`, which starts a copy of the build that has a
/// bundle identifier and a library of its own with `--window-check`.
///
/// The copy is the real app, so its windows are on the screen while this
/// runs. It does not take the keyboard, and it ends by itself.
@MainActor
public enum WindowCheck {
    // Read off the main actor too, where a run decides what it may do.
    public nonisolated static let argument = "--window-check"

    /// Why this run must not be a window check, or `nil` if it may be one.
    /// The check adds notes and tasks, opens and closes windows, and ends
    /// without the app's ordinary quit. Run as the everyday app it would do
    /// all that to the user's library and to the windows the app remembers
    /// for them.
    public static func refusal(environment: [String: String], bundleIdentifier: String?) -> String? {
        if (environment["HERACLES_DATA_DIR"] ?? "").isEmpty {
            return "the window check needs a library of its own: set HERACLES_DATA_DIR to a throwaway folder"
        }
        guard let bundleIdentifier, bundleIdentifier.hasPrefix(ownIdentifier + "."), bundleIdentifier.count > ownIdentifier.count + 1
        else {
            return "the window check runs in a copy of the app with an identifier of its own: use macos/window-check.sh"
        }
        return nil
    }

    /// The everyday app's bundle identifier. A copy made for a check has
    /// one below it.
    static let ownIdentifier = "com.heracles.notes.native"

    static func run(_ model: AppModel) async -> Bool {
        var failures = 0
        func check(_ label: String, _ passed: Bool) {
            print("\(passed ? "PASS" : "FAIL"): \(label)")
            if !passed { failures += 1 }
        }

        // The first window is on its way up when the app has just started.
        let started = await waitUntil { !libraryWindows().isEmpty }
        check("the app opens a window on the library", started)
        check(
            "the check runs on a library of its own",
            DataDirectory.url.path == ProcessInfo.processInfo.environment["HERACLES_DATA_DIR"]
                && model.library.notebooks.count == 1 && model.library.notebooks[0].children.isEmpty)

        // The menu bar.
        let newWindow = menuItem("New Window", in: "File")
        check("File has New Window", newWindow != nil)
        check("Format has Divider", menuItem("Divider", in: "Format") != nil)
        check("Format has Underline", menuItem("Underline", in: "Format") != nil)
        check("Format has Emoji…", menuItem("Emoji…", in: "Format") != nil)
        check(
            "Format still has every other kind of block",
            ["Text", "Heading 1", "Bullet List", "Numbered List", "Task List", "Quote", "Callout", "Toggle", "Code Block"]
                .allSatisfy { menuItem($0, in: "Format") != nil })

        let before = libraryWindows().count
        if let (menu, item) = newWindow {
            menu.performActionForItem(at: menu.index(of: item))
        }
        let opened = await waitUntil { libraryWindows().count == before + 1 }
        check("New Window opens another window on the library", opened)

        // Tasks, each in a window of its own.
        do {
            let notebook = model.library.notebooks[0].note
            let list = try model.store.createNote(new: NewNote(kind: .todoList, parentId: notebook.id, title: "Trip"))
            let column = try require(model.store.listColumns(todoListId: list.id).first, "the new list has no column")
            let ferry = try model.store.createTask(new: NewTask(todoListId: list.id, columnId: column.id, title: "Book the ferry"))
            let tent = try model.store.createTask(new: NewTask(todoListId: list.id, columnId: column.id, title: "Air the tent"))
            let pegs = try model.store.createTask(new: NewTask(todoListId: list.id, parentTaskId: tent.id, title: "Count the pegs"))

            // As a click on a card asks for it.
            model.taskToShow = TaskWindowID(todoListID: list.id, taskID: ferry.id)
            let shown = await waitUntil { windows(titled: "Book the ferry").count == 1 }
            check("a card's task opens in a window of its own", shown)
            check(
                "the board stays in reach behind it: nothing is modal",
                NSApp.modalWindow == nil && libraryWindows().allSatisfy { $0.attachedSheet == nil })
            check("whoever asked was answered", model.taskToShow == nil)

            model.taskToShow = TaskWindowID(todoListID: list.id, taskID: ferry.id)
            await pause()
            check("asked for again, the task's window is still the only one for it", windows(titled: "Book the ferry").count == 1)

            model.taskToShow = TaskWindowID(todoListID: list.id, taskID: tent.id)
            let both = await waitUntil { windows(titled: "Air the tent").count == 1 }
            check("a second task has a window of its own beside the first", both && windows(titled: "Book the ferry").count == 1)

            _ = try model.store.updateTask(id: ferry.id, patch: TaskPatch(title: "Book the night ferry"))
            let renamed = await waitUntil { windows(titled: "Book the night ferry").count == 1 }
            check("a task's window is called what the task is called", renamed && windows(titled: "Book the ferry").isEmpty)

            _ = try model.store.deleteTask(id: ferry.id)
            let closed = await waitUntil { windows(titled: "Book the night ferry").isEmpty }
            check("deleting a task closes its window", closed)
            check("and leaves the other task's window open", windows(titled: "Air the tent").count == 1)

            // A subtask made a card: its own window can be asked for, since
            // it is a card like any other now.
            _ = try model.store.moveTask(id: pegs.id, columnId: column.id, parentTaskId: nil, beforeId: nil)
            model.taskToShow = TaskWindowID(todoListID: list.id, taskID: pegs.id)
            let promoted = await waitUntil { windows(titled: "Count the pegs").count == 1 }
            check("a subtask made a card opens as a task of its own", promoted)

            _ = try model.store.trashNote(id: list.id)
            let allClosed = await waitUntil { windows(titled: "Air the tent").isEmpty && windows(titled: "Count the pegs").isEmpty }
            check("sending a list to the trash closes its tasks' windows", allClosed)
            check("the windows on the library are still there", libraryWindows().count == before + 1)
            check("nothing went wrong along the way", model.lastError == nil)
        } catch {
            check("the check ran to completion (\(error))", false)
        }

        // The GitHub board. This run is on a library of its own, so it
        // connects to nothing: the board shows how to connect, and waits.
        check("File has GitHub Issues", menuItem("GitHub Issues", in: "File") != nil)
        check(
            "File has Library Location…, and it can be chosen",
            menuItem("Library Location…", in: "File").map { $0.1.isEnabled } == true)
        let connects = if case .unavailable = model.github.connection { false } else { true }
        check("a run on a library of its own does not connect to GitHub", !connects)
        do {
            let board = try model.store.openGithubBoard()
            let again = try model.store.openGithubBoard()
            let boards = try model.store.listNotes().filter { $0.kind == .githubBoard }
            check("the library has one GitHub board, however often it is opened", board.id == again.id && boards.count == 1)
            check("it has its eight columns", try model.store.githubBoardColumns().count == 8)
            // As a link to it would: whichever window sees it first shows it.
            model.pendingLink = AppLink(noteID: board.id, blockID: nil)
            let shown = await waitUntil { windows(titled: "GitHub Issues").count == 1 }
            check("the board opens in a window on the library", shown)
            await pause()
            check("and GitHub was asked nothing", model.github.lastLooked == nil && !model.github.isLooking)
            check("nothing went wrong with it", model.lastError == nil)
        } catch {
            check("the GitHub board could be opened (\(error))", false)
        }

        // The sidebar. Nothing here can move a mouse, so a drag is put to
        // the outline view's data source the way AppKit puts one: what the
        // row writes to a pasteboard, whether it may land, and the drop.
        do {
            let notebook = model.library.notebooks[0].note
            let section = try model.store.createNote(new: NewNote(kind: .section, parentId: notebook.id, title: "Travel"))
            let times = try model.store.createNote(new: NewNote(parentId: notebook.id, title: "Ferry times"))
            let packing = try model.store.createNote(new: NewNote(parentId: notebook.id, title: "Packing list"))
            var found: NSOutlineView?
            let listed = await waitUntil {
                found = sidebars().first { titles(in: $0).contains("Packing list") }
                return found != nil
            }
            check("the sidebar lists the library in an outline view", listed)
            let sidebar = try require(found, "there is no sidebar to check")
            let source = try require(sidebar.dataSource, "the sidebar has nothing to answer it")

            func drop(_ title: String, on target: String, at index: Int = NSOutlineViewDropOnItemIndex) throws -> Bool {
                let item = try require(row(titled: title, in: sidebar), "the sidebar has no row called \(title)")
                let onto = try require(row(titled: target, in: sidebar), "the sidebar has no row called \(target)")
                let written = try require(
                    source.outlineView?(sidebar, pasteboardWriterForItem: item) ?? nil, "\(title) cannot be picked up")
                let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-window-check-\(UUID().uuidString)"))
                pasteboard.clearContents()
                pasteboard.writeObjects([written])
                let drag = DragStandIn(pasteboard)
                guard source.outlineView?(sidebar, validateDrop: drag, proposedItem: onto, proposedChildIndex: index) == .move
                else { return false }
                return source.outlineView?(sidebar, acceptDrop: drag, item: onto, childIndex: index) ?? false
            }

            check("a page dropped on a section is taken", try drop("Packing list", on: "Travel"))
            let inside = await waitUntil { model.library.note(packing.id)?.parentId == section.id }
            check("and is inside the section afterwards", inside)
            // It was two rows below the section, after Ferry times. Right
            // under it now, it is the section's own row, and the section
            // has opened to show it.
            let opened = await waitUntil {
                let shown = titles(in: sidebar)
                return shown.firstIndex(of: "Packing list") == shown.firstIndex(of: "Travel").map { $0 + 1 }
            }
            check("the section opens to show it", opened)

            check("a page dropped above its neighbours is taken", try drop("Ferry times", on: notebook.displayTitle, at: 0))
            let first = await waitUntil { model.library.notebooks[0].children.first?.id == times.id }
            check("and is the notebook's first row afterwards", first)
            let reordered = await waitUntil { titles(in: sidebar).firstIndex(of: "Ferry times") == titles(in: sidebar).firstIndex(of: notebook.displayTitle).map { $0 + 1 } }
            check("and the sidebar shows it there", reordered)

            check("a section is not taken inside itself", try !drop("Travel", on: "Packing list"))

            // As a click on a row.
            let chosen = try require(row(titled: "Ferry times", in: sidebar), "the sidebar has no row called Ferry times")
            sidebar.selectRowIndexes([sidebar.row(forItem: chosen)], byExtendingSelection: false)
            let shown = await waitUntil { sidebar.window?.title == "Ferry times" }
            check("choosing a row opens its note in that window", shown)
            check("nothing went wrong in the sidebar", model.lastError == nil)
        } catch {
            check("the sidebar could be checked (\(error))", false)
        }

        // The panes. A pane or a tab is dragged as a row of the sidebar
        // is: the drag is put to the view that lies over a pane while one
        // is dragged, the way AppKit puts one. Three notes side by side,
        // the third a board, then the third across the bottom of the
        // other two.
        do {
            let notes = try model.store.listNotes()
            let times = try require(notes.first { $0.title == "Ferry times" }, "the library has no Ferry times")
            let packing = try require(notes.first { $0.title == "Packing list" }, "the library has no Packing list")
            let chores = try model.store.createNote(
                new: NewNote(kind: .todoList, parentId: model.library.notebooks[0].note.id, title: "Chores"))
            var anchor: WorkspaceAnchorView?
            let found = await waitUntil {
                anchor = anchors().first { $0.workspace?.tree.activeNoteID == times.id }
                return anchor != nil
            }
            check("the window showing a note says whose panes it has", found)
            let workspace = try require(anchor?.workspace, "no window shows Ferry times")
            let window = try require(anchor?.window, "the panes are in no window")
            // Nothing here holds a mouse button down, which is how the
            // window knows a drag is still going.
            workspace.isDragHeld = { true }

            let first = workspace.tree.focusedLeafID
            // The window may have the GitHub board in a tab from before.
            let tabsAtFirst = workspace.tree.leaf(first)?.tabs ?? []
            workspace.open(packing.id, inSplit: .right)
            let second = workspace.tree.focusedLeafID
            let listed = await waitUntil { model.library.note(chores.id) != nil }
            workspace.open(chores.id, inSplit: .right)
            let third = workspace.tree.focusedLeafID
            await pause()
            check(
                "three panes, and nothing lies over them while nothing is dragged",
                listed && workspace.tree.leaves.count == 3 && catchers(in: window).isEmpty)

            func over(_ leafID: String) async throws -> PaneDropView {
                var view: PaneDropView?
                _ = await waitUntil {
                    view = catchers(in: window).first { $0.leafID == leafID && $0.bounds.width > 0 }
                    return view != nil
                }
                return try require(view, "nothing lies over the pane to take a drag")
            }
            /// A drag whose pointer is at a point in a view, from its top left.
            func drag(at x: CGFloat, _ y: CGFloat, in view: NSView) -> DragStandIn {
                let drag = DragStandIn(pasteboard(holding: "a drag"))
                drag.draggingLocation = view.convert(NSPoint(x: x, y: y), to: nil)
                return drag
            }

            // A board takes drags of its own: a card let go on a column.
            // Where it does, the view that lies over it during this kind of
            // drag has to be in front of the column. The point is found
            // with a drag begun and ended at once.
            workspace.beginPaneDrag(.pane(leafID: third))
            let onBoard = try await over(third)
            let column = onBoard.convert(NSPoint(x: 80, y: onBoard.bounds.midY), to: nil)
            workspace.endPaneDrag()
            _ = await waitUntil { catchers(in: window).isEmpty }
            check("a board's column takes drags of its own", taker(at: column, in: window) != nil)

            workspace.beginPaneDrag(.pane(leafID: third))
            let overFirst = try await over(first)
            check("while a pane is dragged, a view lies over every pane to take it", Set(catchers(in: window).map(\.leafID)) == [first, second, third])
            check("over the board, it is in front of the board's own", try await taker(at: column, in: window) === over(third))
            // Two points up from the bottom of the first pane: the edge of
            // the row of three.
            let low = drag(at: overFirst.bounds.midX, overFirst.bounds.maxY - 2, in: overFirst)
            check("held at the bottom edge of a pane in a row, it may land", overFirst.draggingUpdated(low) == .move)
            check(
                "and would land below the whole row",
                workspace.paneDropPlace == .beside(nodeID: workspace.tree.root.id, side: .down))
            // The tint is drawn over the view, and the note under it has
            // views of its own that take drags. Of everything at that
            // point that would take a drag of text, the view must be the
            // one in front. Over a row of tabs it is not there at all, and
            // SwiftUI's own drop is.
            await pause()
            check(
                "with the tint drawn, the view over the pane is the frontmost there that takes a drag",
                taker(at: low.draggingLocation, in: window) === overFirst)
            let onTabs = taker(at: overFirst.convert(NSPoint(x: overFirst.bounds.midX, y: -12), to: nil), in: window)
            check("over a row of tabs, what takes a drag is the row's own", onTabs != nil && !(onTabs is PaneDropView))
            check("let go there, it is taken", overFirst.performDragOperation(low))
            var isTwoOverOne = false
            if case .split(let root) = workspace.tree.root, root.axis == .vertical, root.children.count == 2,
                case .split(let row) = root.children[0], row.axis == .horizontal
            {
                isTwoOverOne = row.children.map(\.id) == [first, second] && root.children[1].id == third
            }
            check("and the window has two panes side by side over the third", isTwoOverOne)
            let uncovered = await waitUntil { catchers(in: window).isEmpty }
            check("and nothing is left lying over the panes", uncovered && workspace.paneDrag == nil)

            // A tab, let go in the middle of another pane. The views that
            // come up for this drag also show how the panes are laid out.
            workspace.beginPaneDrag(.tab(leafID: second, noteID: packing.id))
            let top = try await over(first)
            let right = try await over(second)
            let bottom = try await over(third)
            let widths = top.frameInWindow.width + right.frameInWindow.width
            check(
                "the pane across the bottom is as wide as the two over it, and under them",
                abs(bottom.frameInWindow.width - widths) < 12 && bottom.frameInWindow.maxY <= top.frameInWindow.minY
                    && abs(top.frameInWindow.minY - right.frameInWindow.minY) < 2)
            let middle = drag(at: top.bounds.midX, top.bounds.midY, in: top)
            check("a tab held over the middle of another pane may land", top.draggingUpdated(middle) == .move)
            check("let go there, it is taken", top.performDragOperation(middle))
            check(
                "it joins that pane's tabs, and the pane it left closes",
                workspace.tree.leaf(first)?.tabs == tabsAtFirst + [packing.id] && workspace.tree.leaves.map(\.id) == [first, third])
            let shown = await waitUntil { window.title == "Packing list" }
            check("and its note is the one showing", shown)

            // What would change nothing is not taken.
            workspace.beginPaneDrag(.pane(leafID: first))
            let own = try await over(first)
            // A fifth of the way in: this pane's own left, past the band
            // at the edge that is the whole window's.
            let edge = drag(at: own.bounds.width / 5, own.bounds.midY, in: own)
            check("a pane is not taken beside itself", own.draggingUpdated(edge) == [] && workspace.paneDropPlace == nil)

            // A drag let go somewhere that takes nothing: only the mouse
            // button going up says it is over.
            workspace.isDragHeld = { false }
            let ended = await waitUntil { workspace.paneDrag == nil && catchers(in: window).isEmpty }
            check("a drag let go anywhere else leaves nothing lying over the panes", ended)
            check("nothing went wrong in the panes", model.lastError == nil)
        } catch {
            check("the panes could be checked (\(error))", false)
        }

        // Emoji. Nothing here can press a mouse button, so the menu a
        // right-click brings up is asked of the text view with an event
        // made here, which is all a right-click is to it. The panel that
        // opens is the real one, and the click on a picture is put to it
        // the same way.
        do {
            let notebook = model.library.notebooks[0].note
            let content = #"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Hello world"}]}]}"#
            let note = try model.store.createNote(new: NewNote(parentId: notebook.id, title: "Greetings", content: content))
            model.pendingLink = AppLink(noteID: note.id, blockID: nil)
            var found: BlockEditorView?
            let shown = await waitUntil {
                found = pages().first { $0.editor?.document.blocks.first?.text.string == "Hello world" }
                return found?.window?.title == "Greetings"
            }
            check("a note's text is in an editor in a window", shown)
            let page = try require(found, "no window shows the note")
            let editor = try require(page.editor, "the page has no editor")
            let block = try require(editor.document.blocks.first?.id, "the note has no text")
            let textView = try require(page.textView(for: block), "the text has no view")
            let window = try require(page.window, "the editor is in no window")

            // Between the o and the r of "world".
            editor.select(.caret(block, 8))
            let x = textView.caretX
            editor.select(.caret(block, 0))
            let place = textView.convert(NSPoint(x: x + 1, y: textView.bounds.midY), to: nil)
            let click = try require(
                NSEvent.mouseEvent(
                    with: .rightMouseDown, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                "no click could be made")
            let menu = try require(textView.menu(for: click), "a right-click on text brings up no menu")
            let item = menu.items.firstIndex { $0.title == "Insert Emoji…" }
            check("a right-click on a note's text offers Insert Emoji…", item != nil)
            check("the click selected the word under it, as the system does", textView.selectedRange() == NSRange(location: 6, length: 5))
            menu.performActionForItem(at: try require(item, "the menu has no Insert Emoji…"))

            var panel: EmojiPickerController?
            let opened = await waitUntil {
                panel = pickers().first
                return panel != nil
            }
            check("choosing it opens the panel of emoji", opened)
            let picker = try require(panel, "no panel of emoji opened")
            check("the word is let go of, and the caret is where the click was", textView.selectedRange() == NSRange(location: 8, length: 0))
            let drawn = EmojiCatalog.system.groups.flatMap(\.emoji).count
            check(
                "the panel holds every emoji this Mac draws (\(drawn) of Unicode's), in its nine groups",
                picker.sections.map(\.title) == emojiLibrary().map(\.name) && picker.sections.flatMap(\.tiles).count == drawn
                    && drawn > 1_800)
            check("the panel opened by the text it is for", picker.view.window?.parent === window || picker.view.window === window)

            picker.searchField.stringValue = "party popper"
            picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: picker.searchField))
            await pause()
            check("a word typed in its field finds one", picker.sections.first?.tiles.first?.text == "🎉")
            let first = picker.grid.frame(of: IndexPath(item: 0, section: 0))
            let middle = picker.grid.convert(NSPoint(x: first.midX, y: first.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let press = try require(
                    NSEvent.mouseEvent(
                        with: type, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: picker.view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                    "no click could be made")
                if type == .leftMouseDown { picker.grid.mouseDown(with: press) } else { picker.grid.mouseUp(with: press) }
            }
            let typed = await waitUntil { editor.document.blocks.first?.text.string == "Hello wo🎉rld" }
            check("a click on it types it where the right-click was, and the word is whole", typed)
            let gone = await waitUntil { pickers().isEmpty }
            check("and the panel goes away", gone)
            let saved = await waitUntil { (try? model.store.getDocument(noteId: note.id))?.content.contains("Hello wo🎉rld") == true }
            check("the note is saved with it", saved)

            // The note's icon. The button by its title is SwiftUI's, which
            // nothing in here can press, so the panel is asked for where
            // the button asks for it: of the window's own workspace.
            let workspace = try require(
                anchors().first { $0.window === window }?.workspace, "the window does not say whose panes it has")
            let leaf = try require(
                workspace.tree.leaves.first { $0.tabs.contains(note.id) }?.id, "no pane of the window shows the note")
            workspace.chooseIcon(for: note.id, in: leaf)
            var icons: EmojiPickerController?
            let up = await waitUntil {
                icons = pickers().first
                return icons != nil
            }
            check("asking for the note's icon opens the same panel", up)
            let iconPanel = try require(icons, "no panel opened for the icon")
            check("it is a panel for an icon, in a window over the note's", iconPanel.purpose == .noteIcon && iconPanel.view.window !== window)
            check(
                "it starts with what was chosen lately and what was suggested before",
                iconPanel.sections.prefix(2).map(\.title) == ["Recent", "Suggested"] && iconPanel.sections[0].tiles.first?.text == "🎉"
                    && iconPanel.sections[1].tiles.count == 48)
            check(
                "it is as big as it asks to be, and its pictures are laid out",
                iconPanel.view.frame.size == EmojiPickerController.size && iconPanel.grid.frame(of: IndexPath(item: 0, section: 0)).width > 0)
            check("a note with no icon is offered no Remove", iconPanel.removeButton.isHidden)
            iconPanel.choose("🧭")
            let set = await waitUntil { model.library.note(note.id)?.icon == "🧭" }
            check("choosing one makes it the note's icon", set)
            let closed = await waitUntil { pickers().isEmpty && workspace.iconPanel == nil }
            check("and that panel goes away too", closed)
            check("nothing went wrong with emoji", model.lastError == nil)
        } catch {
            check("emoji could be checked (\(error))", false)
        }

        // Tables, and the files that become them. The menu is read as the
        // menu bar has it, a file is imported the way the open panel's
        // answer is, and a file is dropped on the sidebar by the calls
        // AppKit makes during a drag.
        do {
            let menu = menuItem("Table", in: "Format")?.1.submenu
            menu?.update()
            let wanted = BlockEditorController.tableMenu.filter { !$0.isSeparator }.map(\.title)
            check(
                "Format has Table, with every table command",
                menu.map { $0.items.filter { !$0.isSeparatorItem }.map(\.title) } == wanted)

            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-window-check-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let kit = folder.appendingPathComponent("Kit list.csv")
            try "Item,Qty\nLantern,2\nStove,1\n".write(to: kit, atomically: true, encoding: .utf8)
            let workspace = try require(anchors().first?.workspace, "no window says whose panes it has")
            let imported = workspace.importFiles([kit])
            check("a CSV file is imported as a page", imported.map(\.title) == ["Kit list"])

            var found: BlockEditorView?
            let shown = await waitUntil {
                found = pages().first { $0.editor?.document.blocks.first?.kind == .table }
                return found != nil
            }
            check("which opens showing a table", shown)
            let page = try require(found, "no window shows the table")
            let editor = try require(page.editor, "the page has no editor")
            let table = try require(editor.document.blocks.first, "the page has no table")
            check("the table is one view with three rows of two", page.blockView(for: table.id) is TableBlockView && editor.document.tableSize(table.id).map { [$0.rows, $0.columns] } == [3, 2])

            let cell = try require(editor.document.cell(in: table.id, row: 1, column: 0), "the table has no second row")
            editor.select(.caret(cell.id, cell.text.length))
            check("the caret goes into a cell", (page.window?.firstResponder as? BlockTextView)?.blockID == cell.id)
            let told = await waitUntil { workspace.tableContext?.headerRow == true }
            check("and the window knows it is in a table whose first row is a header row", told)
            editor.insertText("s")
            editor.perform(.rowBelow)
            let saved = await waitUntil {
                let content = (try? model.store.getDocument(noteId: imported[0].id))??.content ?? ""
                return content.contains("Lanterns") && editor.document.tableSize(table.id)?.rows == 4
            }
            check("what is typed in a cell, and a row added from the menu's command, are saved", saved)

            // A file let go on a section of the sidebar.
            let notebook = model.library.notebooks[0].note
            let section = try model.store.createNote(new: NewNote(kind: .section, parentId: notebook.id, title: "Imports"))
            var sidebar: NSOutlineView?
            let listed = await waitUntil {
                sidebar = sidebars().first { titles(in: $0).contains("Imports") }
                return sidebar != nil
            }
            check("the sidebar lists the section to drop on", listed)
            let outline = try require(sidebar, "there is no sidebar to check")
            let source = try require(outline.dataSource, "the sidebar has nothing to answer it")
            let onto = try require(row(titled: "Imports", in: outline), "the sidebar has no row called Imports")
            let dropped = folder.appendingPathComponent("Dropped.csv")
            try "a,b\n1,2\n".write(to: dropped, atomically: true, encoding: .utf8)
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-window-check-\(UUID().uuidString)"))
            pasteboard.clearContents()
            pasteboard.writeObjects([dropped as NSURL])
            let drag = DragStandIn(pasteboard)
            let offered = source.outlineView?(outline, validateDrop: drag, proposedItem: onto, proposedChildIndex: NSOutlineViewDropOnItemIndex)
            check("a file held over a section of the sidebar may be copied there", offered == .copy)
            let taken = source.outlineView?(outline, acceptDrop: drag, item: onto, childIndex: NSOutlineViewDropOnItemIndex) ?? false
            let landed = await waitUntil {
                model.library.notebooks.flatMap(\.children).first { $0.id == section.id }?.children.map(\.note.title) == ["Dropped"]
            }
            check("let go there, it is imported into the section", taken && landed)
            check("nothing went wrong with tables and files", model.lastError == nil)
        } catch {
            check("tables and files could be checked (\(error))", false)
        }

        // PDFs. The menus are read as the menu bar has them, a PDF drawn
        // here is imported the way the open panel's answer is, and one is
        // dropped on the sidebar by the calls AppKit makes during a drag.
        do {
            let commands = [("Export PDF…", "File"), ("Make a Page of Its Text", "Note"), ("Find in PDF…", "Edit")]
            for (title, menu) in commands {
                check("\(menu) has \(title)", menuItem(title, in: menu) != nil)
            }
            check("Find in PDF… is Command-F", menuItem("Find in PDF…", in: "Edit").map { $0.1.keyEquivalent == "f" && $0.1.keyEquivalentModifierMask == .command } == true)

            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-window-check-pdf-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let timetable = folder.appendingPathComponent("Ferry timetable.pdf")
            try SamplePDF.data(pages: SamplePDF.timetable).write(to: timetable)
            let workspace = try require(anchors().first?.workspace, "no window says whose panes it has")
            check("a PDF is not imported in the call that asks for it", workspace.importFiles([timetable]).isEmpty)

            var found: PDFPaneView?
            let shown = await waitUntil {
                found = pdfPanes().first { $0.controller?.pageCount == 3 }
                return found != nil
            }
            check("it arrives, and opens in a pane showing its three pages in the system's PDF view", shown)
            let pane = try require(found?.controller, "no window shows the PDF")
            let pdf = try require(workspace.activeNote, "the window has no note open")
            check("the note is a PDF, called what the file was", pdf.kind == .pdf && pdf.title == "Ferry timetable")
            check("the pages are as wide as the pane, and nothing is left coming in", pane.pdfView.autoScales && pane.pdfView.window != nil && model.importing.isEmpty)
            // Whether the menu bar's items can be chosen is not asked of
            // the menu bar: they follow the window with the keyboard, and
            // this copy of the app is never the one in front. The window
            // is asked what it would answer.
            check(
                "with the PDF open, the window says a page can be made of it and it can be exported",
                workspace.canMakePageOfActivePDF && workspace.canExportMarkdown && workspace.activeNote?.kind == .pdf)
            let asked = workspace.pdfFindRequests
            workspace.findInPDF()
            check("and Find in PDF is passed on to its pane", workspace.pdfFindRequests == asked + 1)

            pane.findText = "midday"
            pane.find()
            // A word is looked for off to the side.
            let looked = await waitUntil { !pane.isFinding }
            check("a word is found, on the second page", looked && pane.pageIndex == 1 && !pane.notFound)
            let kept = await waitUntil { workspace.pdfPlaces[pdf.id]?.pageIndex == 1 }
            check("and the window keeps the place", kept)

            let made = workspace.makePageOfActivePDF()
            let opened = await waitUntil {
                pages().contains { $0.editor?.document.blocks.contains { $0.text.string.contains("Midday 12:15") } == true }
            }
            check("Make a Page of Its Text opens an editor on a page that holds the text", made?.title == "Ferry timetable (text)" && opened)
            workspace.findInPDF()
            check(
                "with the page open, the window says there is no PDF to make a page of or to find in",
                !workspace.canMakePageOfActivePDF && workspace.activeNote?.kind == .page && workspace.pdfFindRequests == asked + 1)

            // A PDF let go on a section of the sidebar.
            let notebook = model.library.notebooks[0].note
            let section = try model.store.createNote(new: NewNote(kind: .section, parentId: notebook.id, title: "Papers"))
            var sidebar: NSOutlineView?
            let listed = await waitUntil {
                sidebar = sidebars().first { titles(in: $0).contains("Papers") }
                return sidebar != nil
            }
            check("the sidebar lists the section to drop on", listed)
            let outline = try require(sidebar, "there is no sidebar to check")
            let source = try require(outline.dataSource, "the sidebar has nothing to answer it")
            let onto = try require(row(titled: "Papers", in: outline), "the sidebar has no row called Papers")
            let tides = folder.appendingPathComponent("Tides.pdf")
            try SamplePDF.data(pages: [["Tide tables", "High water 06:12"]]).write(to: tides)
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-window-check-\(UUID().uuidString)"))
            pasteboard.clearContents()
            pasteboard.writeObjects([tides as NSURL])
            let drag = DragStandIn(pasteboard)
            let offered = source.outlineView?(outline, validateDrop: drag, proposedItem: onto, proposedChildIndex: NSOutlineViewDropOnItemIndex)
            check("a PDF held over a section of the sidebar may be copied there", offered == .copy)
            let taken = source.outlineView?(outline, acceptDrop: drag, item: onto, childIndex: NSOutlineViewDropOnItemIndex) ?? false
            let landed = await waitUntil {
                model.library.notebooks.flatMap(\.children).first { $0.id == section.id }?.children.map(\.note.kind) == [.pdf]
            }
            check("let go there, it is imported into the section as a PDF", taken && landed)
            let tidesShown = await waitUntil { pdfPanes().contains { $0.controller?.pageCount == 1 } }
            check("and is shown", tidesShown)
            check("nothing went wrong with PDFs", model.lastError == nil)
        } catch {
            check("PDFs could be checked (\(error))", false)
        }

        // The whiteboard. Its menus are read as the menu bar has them, one
        // is made the way File ▸ New Whiteboard makes one, a card is made
        // and typed in through the board its pane shows, and a note is put
        // to its canvas as a drop by the calls AppKit makes during a drag.
        do {
            check("File has New Whiteboard", menuItem("New Whiteboard", in: "File") != nil)
            check(
                "File has the two exports of a whiteboard",
                menuItem("Export Whiteboard as PDF…", in: "File") != nil && menuItem("Export Whiteboard as PNG…", in: "File") != nil)
            let boardMenu = NSApp.mainMenu?.items.first { $0.title == "Whiteboard" }?.submenu
            boardMenu?.delegate?.menuNeedsUpdate?(boardMenu ?? NSMenu())
            boardMenu?.update()
            let wanted = HeraclesCommands.boardTools.map(\.title) + ["Duplicate", "Group", "Ungroup", "Bring to Front", "Send to Back", "Colour", "Arrowheads"]
            check(
                "there is a Whiteboard menu, with the tools and what is done to what is selected",
                boardMenu.map { $0.items.filter { !$0.isSeparatorItem }.map(\.title) } == wanted)
            check(
                "View has the four zooms",
                ["Zoom In", "Zoom Out", "Actual Size", "Zoom to Fit"].allSatisfy { menuItem($0, in: "View") != nil })
            check("Group is Command-G", menuItem("Group", in: "Whiteboard").map { $0.1.keyEquivalent == "g" && $0.1.keyEquivalentModifierMask == .command } == true)

            let workspace = try require(anchors().first?.workspace, "no window says whose panes it has")
            let made = try require(workspace.createNote(.whiteboard), "a whiteboard could not be made")
            check("a new whiteboard is a note of its own kind, and is opened", made.kind == .whiteboard && workspace.activeNote?.id == made.id)
            var found: WhiteboardController?
            let shown = await waitUntil {
                found = workspace.focusedBoard
                return found?.canvas.window != nil
            }
            check("it opens in a pane that holds a canvas, in a window", shown)
            let board = try require(found, "no pane shows the whiteboard")
            // The pane is given its size a moment after it is put up.
            let placed = await waitUntil { board.visibleBoard.width > 100 && board.visibleBoard.contains(CGPoint.zero) }
            print("NOTE: a new board's view is \(board.visibleBoard) at zoom \(board.zoom)")
            check("with nothing on it, and its origin in view", board.document.items.isEmpty && placed)
            check(
                "in the middle of the pane, at its true size",
                abs(board.visibleBoard.midX) < 2 && abs(board.visibleBoard.midY) < 2 && board.zoom == 1)
            check("the window knows the board with the keyboard, and its tool", workspace.whiteboardState?.tool == .select)

            // A card, made with the tool and typed in.
            workspace.send(.tool(.card))
            let place = CGPoint(x: board.visibleBoard.midX - 200, y: board.visibleBoard.midY - 120)
            board.pointerDown(at: place, modifiers: [], clicks: 1)
            board.pointerUp(at: place, modifiers: [])
            let card = try require(board.document.items.first, "the tool made no card")
            let typing = board.canvas.window?.firstResponder as? BlockTextView
            check("the card tool makes a card and puts the keyboard in it", card.kind.isCard && board.editingCard == card.id && typing != nil)
            for letter in "Book the ferry" { typing?.insertText(String(letter), replacementRange: typing?.selectedRange() ?? NSRange()) }
            let saved = await waitUntil {
                ((try? model.store.getDocument(noteId: made.id))??.content ?? "").contains("Book the ferry")
            }
            check("what is typed in it is saved without being asked", saved)
            check("and the board is found by it", (try? model.store.searchNotes(query: "ferry", limit: 20).contains { $0.note.id == made.id }) == true)
            board.endEditingIfNeeded()
            check("ending the typing leaves the card selected, and its commands to be chosen", workspace.whiteboardState?.can.contains("duplicate") == true)
            workspace.send(.duplicate)
            check("Duplicate makes a second card", board.document.items.count == 2)

            // A note put to the canvas as a drop.
            let notebook = model.library.notebooks[0].note
            let page = try model.store.createNote(new: NewNote(parentId: notebook.id, title: "Linked page"))
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-window-check-\(UUID().uuidString)"))
            pasteboard.clearContents()
            pasteboard.setString(page.id, forType: .sidebarNote)
            let drag = DragStandIn(pasteboard)
            check("a note held over the canvas may be left there", board.canvas.draggingEntered(drag) == .copy)
            let taken = board.canvas.performDragOperation(drag)
            let link = board.document.items.last
            let named = await waitUntil { (link.flatMap { board.view(of: $0.id) } as? BoardLinkView)?.title == "Linked page" }
            check("let go there, it becomes a link that shows the note's name", taken && named)
            let all = await waitUntil {
                ((try? model.store.getDocument(noteId: made.id))??.content ?? "").contains("boardLink")
            }
            check("and the board is saved with it", all)
            check("nothing went wrong with the whiteboard", model.lastError == nil)
        } catch {
            check("the whiteboard could be checked (\(error))", false)
        }

        // The mind map. Its menus are read as the menu bar has them, with a
        // page and then a map in the pane with the keyboard; one is made the
        // way File ▸ New Mind Map makes one, and typed in, found and shown
        // as an outline through the map its pane shows.
        do {
            check("File has New Mind Map", menuItem("New Mind Map", in: "File") != nil)
            check(
                "File has the three exports of a mind map",
                ["PDF", "PNG", "OPML"].allSatisfy { menuItem("Export Mind Map as \($0)…", in: "File") != nil })
            let mapMenu = NSApp.mainMenu?.items.first { $0.title == "Mind Map" }?.submenu
            mapMenu?.delegate?.menuNeedsUpdate?(mapMenu ?? NSMenu())
            mapMenu?.update()
            let wanted = [
                "Add Child", "Add Sibling", "Add Parent", "Edit Title", "Delete Topic Only", "Duplicate", "Relationship", "Boundary",
                "Summary", "Checkbox", "Marker…", "Label…", "Link…", "Picture…", "Note", "Colour", "Shape", "Look", "Fold",
                "Fold All", "Unfold All", "Show Branch Only", "Show Whole Map",
            ]
            let titles = mapMenu.map { $0.items.filter { !$0.isSeparatorItem }.map(\.title) }
            check("there is a Mind Map menu, with its items in the design's order", titles == wanted)
            if titles != wanted { print("NOTE: the Mind Map menu has \(titles ?? [])") }
            check("Edit has Find in Mind Map…", menuItem("Find in Mind Map…", in: "Edit") != nil)

            // The menu bar takes its keys from the window that is key, which
            // this copy, not being the active app and taking no keyboard,
            // never has. So the keys are read from the rules the menu bar
            // follows, given what the window says has the keyboard.
            func keys(of workspace: Workspace) -> (duplicate: Bool, find: Bool, relationship: KeyEquivalent?, fold: KeyEquivalent?) {
                let state = workspace.mindMapState
                let mapKeys = HeraclesCommands.mapKeys(with: state)
                let command = { (title: String) in mapKeys[title].flatMap { $0.modifiers == .command ? $0.key : nil } }
                return (!HeraclesCommands.duplicatesTheNote(with: workspace.whiteboardState, map: state),
                        HeraclesCommands.findsInTheMap(with: state), command("Relationship"), command("Fold"))
            }

            let workspace = try require(anchors().first?.workspace, "no window says whose panes it has")
            let notebook = model.library.notebooks[0].note
            let page = try model.store.createNote(new: NewNote(parentId: notebook.id, title: "Packing notes"))
            workspace.open(page.id)
            let notes = await waitUntil {
                let now = keys(of: workspace)
                return workspace.activeNote?.id == page.id && !now.duplicate && !now.find && now.relationship == nil && now.fold == nil
            }
            check("with a page in the pane, Command-D is the note's and Command-F is Find in PDF's", notes)

            let made = try require(workspace.createNote(.mindMap), "a mind map could not be made")
            check("a new mind map is a note of its own kind, and is opened", made.kind == .mindMap && workspace.activeNote?.id == made.id)
            var found: MindMapController?
            let shown = await waitUntil {
                found = workspace.focusedMap
                return found?.canvas.window != nil
            }
            check("it opens in a pane that holds a canvas, in a window", shown)
            let map = try require(found, "no pane shows the mind map")
            let centre = map.document.rootID
            // The pane is given its size a moment after it is put up.
            let placed = await waitUntil {
                guard let frame = map.layout.frames[centre] else { return false }
                return map.visibleMap.width > 100 && abs(map.visibleMap.midX - frame.midX) < 2 && abs(map.visibleMap.midY - frame.midY) < 2
            }
            print("NOTE: a new map's view is \(map.visibleMap) at zoom \(map.zoom), its centre \(map.layout.frames[centre] ?? .null)")
            check("its centre is in the middle of the pane, at its true size", placed && map.zoom == 1)
            let ready = await waitUntil { map.typing == centre && map.canvas.window?.firstResponder === map.textView }
            check("with the caret in it", ready)
            let maps = keys(of: workspace)
            check("with the map in the pane, Command-D and Command-F are the map's", maps.duplicate && maps.find)
            check("Relationship is Command-L", maps.relationship == KeyEquivalent("l"))
            check("Fold is Command-/", maps.fold == KeyEquivalent("/"))

            // A centre and a topic, typed.
            func type(_ text: String) {
                for letter in text {
                    guard let view = map.canvas.window?.firstResponder as? TopicTextView else { return }
                    view.insertText(String(letter), replacementRange: view.selectedRange())
                }
            }
            type("Harbour plans")
            (map.canvas.window?.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.insertTab(_:)))
            type("Book the zzmapferry")
            (map.canvas.window?.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            check("a centre and a topic are typed", map.document.children(of: centre).map(map.document.plainTitle) == ["Book the zzmapferry"])
            let saved = await waitUntil {
                ((try? model.store.getDocument(noteId: made.id))??.content ?? "").contains("zzmapferry")
            }
            check("what is typed is saved without being asked", saved)
            check("and the map is found by it", (try? model.store.searchNotes(query: "zzmapferry", limit: 20).contains { $0.note.id == made.id }) == true)
            let named = await waitUntil { model.library.note(made.id)?.title == "Harbour plans" }
            check("and is named for its centre", named)

            workspace.sendToMap(.outline(true))
            let outline = await waitUntil { map.isOutline && map.layout.isOutline && workspace.mindMapState?.isOutline == true }
            check("View ▸ as Outline shows the same map as a list", outline && map.layout.frames.count == 2)
            workspace.sendToMap(.outline(false))
            let back = await waitUntil { !map.isOutline && !map.layout.isOutline }
            check("and back as a map", back && map.layout.frames.count == 2)
            check("nothing went wrong with the mind map", model.lastError == nil)
        } catch {
            check("the mind map could be checked (\(error))", false)
        }

        print(failures == 0 ? "\nWINDOW CHECK PASSED" : "\nWINDOW CHECK FAILED (\(failures))")
        return failures == 0
    }

    /// The panes showing a PDF, in windows.
    private static func pdfPanes() -> [PDFPaneView] {
        func find(in view: NSView) -> [PDFPaneView] {
            ((view as? PDFPaneView).map { [$0] } ?? []) + view.subviews.flatMap(find)
        }
        return NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(find)
    }

    /// The editors of the notes showing in windows.
    private static func pages() -> [BlockEditorView] {
        func find(in view: NSView) -> [BlockEditorView] {
            ((view as? BlockEditorView).map { [$0] } ?? []) + view.subviews.flatMap(find)
        }
        return NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(find)
    }

    /// The panels of emoji that are up, in whatever window each is in.
    private static func pickers() -> [EmojiPickerController] {
        func find(in view: NSView) -> [EmojiGridView] {
            ((view as? EmojiGridView).map { [$0] } ?? []) + view.subviews.flatMap(find)
        }
        return NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(find)
            .compactMap { $0.delegate as? EmojiPickerController }
    }


    /// The marks that say whose panes a window has.
    private static func anchors() -> [WorkspaceAnchorView] {
        func find(in view: NSView) -> [WorkspaceAnchorView] {
            ((view as? WorkspaceAnchorView).map { [$0] } ?? []) + view.subviews.flatMap(find)
        }
        return NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(find)
    }

    /// The views lying over a window's panes to take a drag.
    private static func catchers(in window: NSWindow) -> [PaneDropView] {
        func find(in view: NSView) -> [PaneDropView] {
            ((view as? PaneDropView).map { [$0] } ?? []) + view.subviews.flatMap(find)
        }
        return window.contentView.map(find) ?? []
    }

    /// The frontmost view at a point of a window that is registered to
    /// take a drag of text. AppKit finds who takes a drag among the views
    /// registered for what it carries, front to back, and not by where a
    /// click would go: SwiftUI's own drops are views a click passes through.
    private static func taker(at point: NSPoint, in window: NSWindow) -> NSView? {
        let carried: Set<NSPasteboard.PasteboardType> = [
            .string, NSPasteboard.PasteboardType("public.text"), NSPasteboard.PasteboardType("public.plain-text"),
            NSPasteboard.PasteboardType("public.data"), NSPasteboard.PasteboardType("public.item"),
        ]
        func find(in view: NSView) -> NSView? {
            guard !view.isHidden else { return nil }
            // The last subview is the one in front.
            for subview in view.subviews.reversed() {
                if let found = find(in: subview) { return found }
            }
            let takes = !carried.isDisjoint(with: view.registeredDraggedTypes) && view.convert(view.bounds, to: nil).contains(point)
            return takes ? view : nil
        }
        return window.contentView.flatMap(find)
    }

    private static func pasteboard(holding string: String) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-window-check-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
        return pasteboard
    }

    /// The sidebars of the windows on the library.
    private static func sidebars() -> [NSOutlineView] {
        func find(in view: NSView) -> [NSOutlineView] {
            if let outline = view as? NSOutlineView, outline.dataSource is SidebarOutlineController { return [outline] }
            return view.subviews.flatMap(find)
        }
        return NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(find)
    }

    /// What a sidebar's rows say, top to bottom.
    private static func titles(in sidebar: NSOutlineView) -> [String] {
        (0..<sidebar.numberOfRows).compactMap { (sidebar.item(atRow: $0) as? SidebarItem)?.row.title }
    }

    private static func row(titled title: String, in sidebar: NSOutlineView) -> SidebarItem? {
        (0..<sidebar.numberOfRows).lazy.compactMap { sidebar.item(atRow: $0) as? SidebarItem }.first { $0.row.title == title }
    }

    private struct Missing: Error, CustomStringConvertible {
        let description: String
    }

    private static func require<T>(_ value: T?, _ what: String = "a value the check needs is missing") throws -> T {
        guard let value else { throw Missing(description: what) }
        return value
    }

    /// Windows showing with this title. One that is a tab behind another
    /// counts: where the system prefers tabs, a new window arrives as one.
    private static func windows(titled title: String) -> [NSWindow] {
        NSApp.windows.filter { $0.title == title && ($0.isVisible || ($0.tabbedWindows?.count ?? 0) > 1) }
    }

    /// The windows on the library. With no note open one is called by the
    /// app's name, and the check opens no note.
    private static func libraryWindows() -> [NSWindow] { windows(titled: "Heracles") }

    /// A menu's item as the menu bar has it now.
    private static func menuItem(_ title: String, in menuTitle: String) -> (NSMenu, NSMenuItem)? {
        guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == menuTitle })?.submenu else { return nil }
        // The items are filled in when the menu is about to open.
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        return menu.items.first { $0.title == title }.map { (menu, $0) }
    }

    private static func pause() async {
        try? await Task.sleep(for: .milliseconds(600))
    }

    private static func waitUntil(timeout: Duration = .seconds(10), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}

/// Stands in for a drag in progress, for the window check. All a drop is
/// asked about is what is on its pasteboard, and for a pane where in the
/// window the pointer is.
private final class DragStandIn: NSObject, NSDraggingInfo {
    private let pasteboard: NSPasteboard

    init(_ pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint = .zero
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

extension NSView {
    /// Where the view is in its window.
    fileprivate var frameInWindow: NSRect { convert(bounds, to: nil) }
}
