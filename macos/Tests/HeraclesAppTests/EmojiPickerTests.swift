import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The panel in a window nobody sees, over every emoji in Unicode's list.
@MainActor
final class PickerHarness {
    final class Chosen {
        var all: [String?] = []
    }

    let memory = EmojiMemory(defaults: nil)
    let chosen = Chosen()
    let picker: EmojiPickerController
    let window: NSWindow

    init(_ purpose: EmojiPurpose = .text, current: String? = nil, canRemove: Bool = false, recent: [String] = [], tone: Int = 0) {
        _ = NSApplication.shared
        for text in recent.reversed() { memory.note(text) }
        memory.tone = tone
        let chosen = chosen
        picker = EmojiPickerController(
            purpose: purpose, current: current, canRemove: canRemove, catalog: EmojiCatalog(draws: { _ in true }), memory: memory
        ) { chosen.all.append($0) }
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: EmojiPickerController.size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = picker
        layout()
    }

    func layout() {
        window.layoutIfNeeded()
        picker.grid.layoutSubtreeIfNeeded()
    }

    var titles: [String] { picker.sections.map(\.title) }

    /// Type into the search field, as the keyboard does.
    func type(_ text: String) {
        picker.searchField.stringValue = text
        picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: picker.searchField))
        layout()
    }

    /// A key that is a command, pressed in the search field.
    @discardableResult
    func press(_ selector: Selector) -> Bool {
        picker.control(picker.searchField, textView: NSTextView(), doCommandBy: selector)
    }

    func path(of text: String) -> IndexPath? {
        for (section, held) in picker.sections.enumerated() {
            if let item = held.tiles.firstIndex(where: { $0.text == text }) { return IndexPath(item: item, section: section) }
        }
        return nil
    }

    /// A mouse event at the middle of a picture, or of any rectangle of
    /// the grid.
    func mouse(_ type: NSEvent.EventType, in frame: NSRect) -> NSEvent {
        let point = picker.grid.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        return NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func frame(of text: String) -> NSRect {
        guard let path = path(of: text) else { return .zero }
        picker.grid.scrollToItems(at: [path], scrollPosition: .centeredVertically)
        layout()
        return picker.grid.frame(of: path)
    }

    func click(_ text: String) {
        let frame = frame(of: text)
        picker.grid.mouseDown(with: mouse(.leftMouseDown, in: frame))
        picker.grid.mouseUp(with: mouse(.leftMouseUp, in: frame))
    }

    func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
    }
}

private let returnKey: UInt16 = 36
private let spaceKey: UInt16 = 49
private let upKey: UInt16 = 126
private let groups = emojiLibrary().map(\.name)

@MainActor
struct EmojiPickerTests {
    @Test func thePanelShowsEveryGroupEightPicturesToARow() {
        let harness = PickerHarness()
        #expect(harness.titles == groups)
        #expect(harness.picker.grid.numberOfSections == 9)
        #expect(harness.picker.grid.numberOfItems(inSection: 0) == emojiLibrary()[0].emoji.count)
        // The first eight share a row, and the ninth starts the next.
        let first = harness.picker.grid.frame(of: IndexPath(item: 0, section: 0))
        let eighth = harness.picker.grid.frame(of: IndexPath(item: 7, section: 0))
        let ninth = harness.picker.grid.frame(of: IndexPath(item: 8, section: 0))
        #expect(first.minY == eighth.minY && eighth.minX > first.minX)
        #expect(ninth.minY > first.minY && ninth.minX == first.minX)
        #expect(harness.picker.view.frame.size == EmojiPickerController.size)
    }

    @Test func aNotesIconHasWhatWasSuggestedBeforeAndWhatWasChosenLately() {
        #expect(PickerHarness(.noteIcon).titles == ["Suggested"] + groups)
        #expect(PickerHarness(.noteIcon, recent: ["🦊"]).titles == ["Recent", "Suggested"] + groups)
        #expect(PickerHarness(.text, recent: ["🦊"]).titles == ["Recent"] + groups)
    }

    @Test func whatIsTypedIsLookedForAndTheFirstFoundIsMarked() {
        let harness = PickerHarness()
        harness.type("red heart")
        #expect(harness.picker.sections.count == 1)
        #expect(harness.picker.sections[0].tiles.first?.text == "❤️")
        #expect(harness.picker.grid.numberOfSections == 1)
        #expect(harness.picker.grid.selectionIndexPaths == [IndexPath(item: 0, section: 0)])
        #expect(harness.picker.nameLabel.stringValue == "red heart")
        // Taking the letters away brings everything back.
        harness.type("")
        #expect(harness.titles == groups)
        #expect(harness.picker.grid.selectionIndexPaths.isEmpty)
        #expect(harness.picker.nameLabel.stringValue == "Choose an emoji")
    }

    @Test func returnTakesTheFirstFound() {
        let harness = PickerHarness()
        harness.type("red heart")
        #expect(harness.press(#selector(NSResponder.insertNewline(_:))))
        #expect(harness.chosen.all == ["❤️"])
        #expect(harness.memory.recent == ["❤️"])
    }

    @Test func returnWithNothingFoundChoosesNothing() {
        let harness = PickerHarness()
        #expect(harness.press(#selector(NSResponder.insertNewline(_:))))
        harness.type("qqqzzz")
        #expect(harness.titles == ["No emoji found"])
        #expect(harness.press(#selector(NSResponder.insertNewline(_:))))
        #expect(harness.chosen.all.isEmpty)
        #expect(harness.memory.recent.isEmpty)
    }

    @Test func aClickOnAPictureChoosesIt() {
        let harness = PickerHarness()
        harness.click("🦊")
        #expect(harness.chosen.all == ["🦊"])
        #expect(harness.memory.recent == ["🦊"])
    }

    @Test func aClickThatEndsSomewhereElseChoosesNothing() {
        let harness = PickerHarness()
        let grin = harness.frame(of: "😀")
        // On a heading.
        let heading = NSRect(x: grin.minX, y: grin.minY - 14, width: 10, height: 4)
        harness.picker.grid.mouseDown(with: harness.mouse(.leftMouseDown, in: heading))
        harness.picker.grid.mouseUp(with: harness.mouse(.leftMouseUp, in: heading))
        // Down on one picture and up on another.
        harness.picker.grid.mouseDown(with: harness.mouse(.leftMouseDown, in: grin))
        harness.picker.grid.mouseUp(with: harness.mouse(.leftMouseUp, in: grin.offsetBy(dx: grin.width * 2, dy: 0)))
        #expect(harness.chosen.all.isEmpty)
    }

    @Test func theToneChosenIsRememberedAndEveryHandTakesIt() {
        let harness = PickerHarness(.noteIcon)
        #expect(harness.picker.tonePopUp.numberOfItems == 6)
        #expect(harness.path(of: "👋") != nil)
        harness.picker.tonePopUp.selectItem(at: 3)
        harness.picker.tonePopUp.sendAction(harness.picker.tonePopUp.action, to: harness.picker.tonePopUp.target)
        harness.layout()
        #expect(harness.memory.tone == 3)
        #expect(harness.path(of: "👋") == nil)
        harness.click("👋🏽")
        #expect(harness.chosen.all == ["👋🏽"])
        // The next panel opens in the same tone.
        let next = PickerHarness(tone: 3)
        #expect(next.picker.tonePopUp.indexOfSelectedItem == 3)
        #expect(next.path(of: "👋🏽") != nil)
    }

    @Test func aPictureOffersEveryToneOfItselfWhateverTheToneIs() throws {
        let harness = PickerHarness(tone: 2)
        let shake = harness.frame(of: "🤝🏼")
        let menu = try #require(harness.picker.grid.menu(for: harness.mouse(.rightMouseDown, in: shake)))
        // None, the five, and the twenty pairings.
        #expect(menu.items.count == 26)
        #expect(menu.items.prefix(3).map(\.title) == ["🤝", "🤝🏻", "🤝🏼"])
        #expect(menu.items[6].title == "🫱🏻‍🫲🏼")
        menu.performActionForItem(at: 6)
        #expect(harness.chosen.all == ["🫱🏻‍🫲🏼"])
        // A face has no tones to offer.
        #expect(harness.picker.grid.menu(for: harness.mouse(.rightMouseDown, in: harness.frame(of: "😀"))) == nil)
    }

    @Test func removeIsOfferedOnlyForAnIconThatIsThere() {
        #expect(PickerHarness(.noteIcon).picker.removeButton.isHidden)
        #expect(PickerHarness(.text, current: "😀", canRemove: false).picker.removeButton.isHidden)
        let harness = PickerHarness(.noteIcon, current: "📝", canRemove: true)
        #expect(!harness.picker.removeButton.isHidden)
        harness.picker.removeButton.performClick(nil)
        #expect(harness.chosen.all == [nil])
        // Taking an icon away is not choosing one.
        #expect(harness.memory.recent.isEmpty)
    }

    @Test func theIconANoteHasIsMarkedInWhateverToneItIs() {
        let harness = PickerHarness(.noteIcon, current: "🏃🏽")
        #expect(harness.picker.isCurrent(EmojiTile(text: "🏃", name: "", variants: [])))
        #expect(harness.picker.isCurrent(EmojiTile(text: "🏃🏽", name: "", variants: [])))
        #expect(!harness.picker.isCurrent(EmojiTile(text: "📝", name: "", variants: [])))
        #expect(!PickerHarness(.text).picker.isCurrent(EmojiTile(text: "🏃", name: "", variants: [])))
    }

    @Test func downGoesIntoThePicturesWhereReturnAndSpaceChoose() {
        let harness = PickerHarness()
        #expect(harness.press(#selector(NSResponder.moveDown(_:))))
        #expect(harness.window.firstResponder === harness.picker.grid)
        #expect(harness.picker.grid.selectionIndexPaths == [IndexPath(item: 0, section: 0)])
        #expect(harness.picker.nameLabel.stringValue == "grinning face")
        harness.picker.grid.keyDown(with: harness.key(returnKey))
        harness.picker.grid.keyDown(with: harness.key(spaceKey))
        #expect(harness.chosen.all == ["😀", "😀"])
    }

    @Test func upFromTheFirstRowGoesBackToTheField() {
        let harness = PickerHarness()
        harness.press(#selector(NSResponder.moveDown(_:)))
        harness.picker.grid.keyDown(with: harness.key(upKey))
        #expect(harness.window.firstResponder !== harness.picker.grid)
        #expect(harness.picker.searchField.currentEditor() != nil)
    }

    @Test func thePictureUnderThePointerIsNamedAtTheFoot() {
        let harness = PickerHarness(.noteIcon)
        #expect(harness.picker.nameLabel.stringValue == "Choose an icon")
        let fox = harness.frame(of: "🦊")
        harness.picker.grid.mouseMoved(with: harness.mouse(.mouseMoved, in: fox))
        #expect(harness.picker.nameLabel.stringValue == "fox")
        harness.picker.grid.mouseExited(with: harness.mouse(.mouseMoved, in: fox))
        #expect(harness.picker.nameLabel.stringValue == "Choose an icon")
    }

    @Test func aButtonForEachSectionJumpsToIt() throws {
        let harness = PickerHarness(.noteIcon, recent: ["🦊"])
        let buttons = harness.picker.groupButtons
        #expect(buttons.map(\.toolTip) == harness.titles)
        #expect(harness.picker.activeSection == 0)
        // Travel & Places: neither the first nor the last, so the grid can
        // put its heading at the very top.
        let travel = try #require(harness.titles.firstIndex(of: "Travel & Places"))
        buttons[travel].performClick(nil)
        harness.layout()
        let heading = try #require(harness.picker.grid.layoutAttributesForSupplementaryElement(
            ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: travel)))
        #expect(abs(harness.picker.grid.visibleRect.minY - heading.frame.minY) < 1)
        #expect(harness.picker.activeSection == travel)
    }

    @Test func whileSomethingIsLookedForTheButtonsAreOff() {
        let harness = PickerHarness()
        #expect(harness.picker.groupButtons.allSatisfy { $0.isEnabled })
        harness.type("fox")
        #expect(harness.picker.groupButtons.allSatisfy { !$0.isEnabled })
        harness.type("")
        #expect(harness.picker.groupButtons.allSatisfy { $0.isEnabled })
    }

    @Test func aPictureIsAButtonThatSaysItsName() throws {
        let harness = PickerHarness()
        let path = try #require(harness.path(of: "😀"))
        let cell = try #require(harness.picker.grid.item(at: path)?.view as? EmojiCellView)
        let isElement = cell.isAccessibilityElement()
        let role = cell.accessibilityRole()
        let label = cell.accessibilityLabel()
        let pressed = cell.accessibilityPerformPress()
        #expect(isElement && pressed)
        #expect(role == .button)
        #expect(label == "grinning face")
        #expect(harness.chosen.all == ["😀"])
    }
}
