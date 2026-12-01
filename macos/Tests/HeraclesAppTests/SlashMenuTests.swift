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
            "Quote", "Callout", "Toggle", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3", "Divider", "Code",
        ])
    }

    @Test func aBlockIsFoundByItsOtherNames() {
        #expect(titles("collapsible") == toggles)
        #expect(titles("fold") == toggles)
        #expect(titles("separator") == ["Divider"])
        #expect(titles("line") == ["Divider"])
        #expect(titles("header") == headings + Array(toggles.dropFirst()))
        #expect(titles("H1") == ["Heading 1"])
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
