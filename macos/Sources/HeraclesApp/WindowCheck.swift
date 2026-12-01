import AppKit
import Foundation
import HeraclesCore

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

        print(failures == 0 ? "\nWINDOW CHECK PASSED" : "\nWINDOW CHECK FAILED (\(failures))")
        return failures == 0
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
/// asked about is what is on its pasteboard.
private final class DragStandIn: NSObject, NSDraggingInfo {
    private let pasteboard: NSPasteboard

    init(_ pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint { .zero }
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
