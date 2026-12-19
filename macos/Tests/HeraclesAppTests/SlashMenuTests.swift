import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// The titles the slash menu offers for what was typed after the slash.
private func titles(_ query: String) -> [String] {
    SlashCommand.matching(query).map(\.title)
}

private let toggles = ["Toggle", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3"]
private let headings = ["Heading 1", "Heading 2", "Heading 3", "Heading 4"]

struct SlashCommandTests {
    @Test func theCommandsInOrder() {
        #expect(SlashCommand.all.map(\.title) == [
            "Text", "Heading 1", "Heading 2", "Heading 3", "Heading 4", "Bullet list", "Numbered list", "Task list",
            "Quote", "Callout", "Toggle", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3", "Table", "Divider",
            "Code",
        ])
    }

    @Test func aBlockIsFoundByItsOtherNames() {
        #expect(titles("collapsible") == toggles)
        #expect(titles("fold") == toggles)
        #expect(titles("separator") == ["Divider"])
        #expect(titles("line") == ["Divider"])
        #expect(titles("header") == headings + Array(toggles.dropFirst()))
        #expect(titles("H1") == ["Heading 1"])
        for name in ["grid", "rows", "columns", "spreadsheet", "tab"] {
            #expect(titles(name) == ["Table"], "\(name)")
        }
        #expect(titles("zzz").isEmpty)
    }

    @Test func titlesComeBeforeOtherNames() {
        #expect(titles("li") == ["Bullet list", "Numbered list", "Task list", "Divider"])
        #expect(titles("hea") == headings + Array(toggles.dropFirst()))
    }

    @Test func aCommandWithTwoNamesThatMatchIsListedOnce() {
        // "collapse" and "collapsible" both begin with this.
        #expect(titles("coll") == toggles)
    }

    @Test func everyOtherNameIsOneLowercaseWord() {
        #expect(SlashCommand.all.allSatisfy { !$0.otherNames.isEmpty })
        for name in SlashCommand.all.flatMap(\.otherNames) {
            // A space typed after the slash closes the menu, so a name with one could never be typed.
            #expect(!name.isEmpty && !name.contains(" ") && name == name.lowercased(), "\(name)")
        }
    }
}

@MainActor
struct SlashMenuEditingTests {
    @Test func theMenuMakesAToggleHeading() {
        let harness = EditorHarness(p("a"))
        harness.caret("a", 0)
        harness.type("/fold")
        #expect(harness.editor.slashCommands.map(\.title) == toggles)
        harness.press(#selector(NSResponder.moveDown(_:)))
        harness.press(#selector(NSResponder.moveDown(_:)))
        harness.press(#selector(NSResponder.insertNewline(_:)))
        #expect(harness.outline == "toggle#n1\n  h2#a")
        #expect(harness.selection == "a|0")
        #expect(harness.editor.page.slashMenu.isHidden)
    }
}

@MainActor
struct SlashMenuScrollingTests {
    /// How tall the menu is with this many rows showing.
    private func height(rows: Int) -> CGFloat { CGFloat(rows * 30 + 8) }

    /// An editor with the menu open on what was typed.
    private func open(_ typed: String = "/") -> (harness: EditorHarness, menu: SlashMenuView) {
        let harness = EditorHarness(p("a"))
        harness.caret("a", 0)
        harness.type(typed)
        return (harness, harness.editor.page.slashMenu)
    }

    @Test func nineRowsShowAndAScrollBarSaysThereAreMore() {
        let (harness, menu) = open()
        withExtendedLifetime(harness) {
            #expect(menu.frame.height == height(rows: 9))
            #expect(menu.showsScrollBar)
            // The kind that is drawn the whole time, not only while scrolling.
            #expect(menu.scrollView.scrollerStyle == .legacy)
            #expect(menu.visibleTitles == Array(SlashCommand.all.map(\.title).prefix(9)))
        }
    }

    @Test func aListThatFitsHasNoScrollBar() {
        let (harness, menu) = open("/hea")
        withExtendedLifetime(harness) {
            #expect(menu.frame.height == height(rows: 7))
            #expect(!menu.showsScrollBar)
            #expect(menu.visibleTitles.count == 7)
        }
    }

    @Test func theScrollBarTakesNoRoomFromTheRows() {
        // A row's words fit the same with the bar beside them as without it.
        let (first, all) = open()
        let (second, few) = open("/hea")
        withExtendedLifetime((first, second)) {
            #expect(all.showsScrollBar && !few.showsScrollBar)
            #expect(all.scrollView.contentSize.width == few.scrollView.contentSize.width)
        }
    }

    @Test func theSelectedRowIsAlwaysInView() {
        let (harness, menu) = open()
        // Up from the first row is the last.
        harness.press(#selector(NSResponder.moveUp(_:)))
        #expect(menu.visibleTitles.last == "Code")
        #expect(menu.visibleTitles.count == 9)
        harness.press(#selector(NSResponder.moveDown(_:)))
        #expect(menu.visibleTitles.first == "Text")
    }

    @Test func aClickChoosesTheRowUnderThePointerWhereverTheListIsScrolledTo() throws {
        let (harness, menu) = open()
        menu.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 5 * 30))
        menu.scrollView.reflectScrolledClipView(menu.scrollView.contentView)
        #expect(menu.visibleTitles.first == "Bullet list")
        // The middle of the first row that shows.
        let point = menu.convert(NSPoint(x: 60, y: 4 + 15), to: nil)
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: harness.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let under = try #require(menu.superview.flatMap { menu.hitTest($0.convert(point, from: nil)) })
        under.mouseDown(with: click)
        #expect(harness.outline == "bullet#a")
    }

    @Test func theWheelOverTheMenuIsTheMenus() throws {
        let (harness, menu) = open()
        // A scroll goes to the scroll view nearest the view under the pointer.
        let page = try #require(harness.editor.page)
        let clip = try #require(page.superview)
        let under = try #require(page.hitTest(clip.convert(NSPoint(x: menu.frame.midX, y: menu.frame.midY), from: page)))
        #expect(under.enclosingScrollView === menu.scrollView)
    }

    @Test func whenTheListShrinksItComesBackIntoRange() {
        let (harness, menu) = open()
        // To the end of the list, then a letter that leaves fewer rows.
        harness.press(#selector(NSResponder.moveUp(_:)))
        harness.type("c")
        // Table is among them: it is found by "columns".
        #expect(menu.items.count == 9)
        #expect(!menu.showsScrollBar)
        #expect(menu.visibleTitles.first == "Callout")
        #expect(menu.items.indices.contains(menu.selected) && menu.visibleTitles.contains(menu.items[menu.selected].title))
    }
}

@MainActor
struct SlashMenuItemTests {
    @Test func theMenuShowsItemsThatAreNotBlocks() {
        _ = NSApplication.shared
        let menu = SlashMenuView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(menu)
        let items = [
            SlashMenuItem(title: "Marker", detail: "A sign beside the title", symbol: "flag"),
            SlashMenuItem(title: "Label", detail: "A word under the title", symbol: "tag"),
            SlashMenuItem(title: "Link", detail: "Somewhere to go", symbol: "link"),
        ]
        menu.emptyText = "No such thing"
        menu.items = items
        #expect(menu.items == items)
        #expect(menu.frame.height == CGFloat(3 * 30 + 8))
        #expect(menu.visibleTitles == ["Marker", "Label", "Link"])
        #expect(menu.shownInsteadOfRows == nil)

        menu.items = []
        #expect(menu.visibleTitles.isEmpty)
        #expect(menu.shownInsteadOfRows == "No such thing")
        #expect(SlashMenuView().emptyText == "No such block", "a block's menu says so by default")
        #expect(SlashCommand.all[0].menuItem == SlashMenuItem(title: "Text", detail: "Plain paragraph", symbol: "text.alignleft"))
    }
}
