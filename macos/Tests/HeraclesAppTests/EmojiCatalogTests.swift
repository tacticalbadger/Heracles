import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// An emoji made up for a test.
func emoji(_ text: String, _ name: String = "", tones: [String] = [], mixed: [String] = []) -> Emoji {
    Emoji(text: text, name: name, keywords: [], since: "1.0", tones: tones, mixedTones: mixed)
}

private let waveTones = ["👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"]
private let wave = emoji("👋", "waving hand", tones: waveTones)
private let grin = emoji("😀", "grinning face")
private let shake = emoji("🤝", "handshake", tones: ["🤝🏻", "🤝🏼", "🤝🏽", "🤝🏾", "🤝🏿"], mixed: ["🫱🏻‍🫲🏼", "🫱🏻‍🫲🏽"])

private func catalog(_ groups: [EmojiGroup], without missing: Set<String> = []) -> EmojiCatalog {
    EmojiCatalog(groups: groups) { !missing.contains($0) }
}

struct EmojiGlyphsTests {
    @Test func theSystemDrawsEmojiOfEveryShape() {
        // One character, one with the selector that asks for a picture, a
        // flag, a keycap, a skin tone, a family joined from four, and two
        // people in two tones, which the font draws as two glyphs in the
        // room of one.
        for text in ["😀", "❤️", "🇫🇷", "#️⃣", "👋🏽", "👨‍👩‍👧‍👦", "🧑🏻‍🤝‍🧑🏼", "🏴󠁧󠁢󠁷󠁬󠁳󠁿"] {
            #expect(EmojiGlyphs.systemDraws(text), "\(text)")
        }
    }

    @Test func whatIsNotOneEmojiIsNotDrawnAsOne() {
        // A letter, two emoji, a face with a skin tone it does not take, a
        // join nobody defined, a flag for no country, a character nobody
        // assigned, and nothing.
        for text in ["a", "😀😀", "😀🏽", "🧑‍🦄", "🇺🇿🇿", "\u{E000}", "\u{1FAFF}", "", "\u{FE0F}"] {
            #expect(!EmojiGlyphs.systemDraws(text), "\(Array(text.unicodeScalars).map { String($0.value, radix: 16) })")
        }
    }
}

struct EmojiCatalogTests {
    @Test func whatTheSystemCannotDrawIsLeftOut() {
        let found = catalog(
            [EmojiGroup(name: "Faces", emoji: [grin, emoji("🫫", "cracking face")]), EmojiGroup(name: "New", emoji: [emoji("🫹")])],
            without: ["🫫", "🫹"])
        #expect(found.groups.map(\.name) == ["Faces"])
        #expect(found.groups[0].emoji.map(\.text) == ["😀"])
    }

    @Test func anEmojiWhoseTonesCannotAllBeDrawnIsOfferedWithoutThem() {
        let found = catalog([EmojiGroup(name: "Hands", emoji: [wave])], without: ["👋🏽"])
        #expect(found.groups[0].emoji[0].text == "👋")
        #expect(found.groups[0].emoji[0].tones.isEmpty)
    }

    @Test func aPairingThatCannotBeDrawnIsLeftOut() {
        let found = catalog([EmojiGroup(name: "Hands", emoji: [shake])], without: ["🫱🏻‍🫲🏽"])
        #expect(found.groups[0].emoji[0].tones.count == 5)
        #expect(found.groups[0].emoji[0].mixedTones == ["🫱🏻‍🫲🏼"])
    }

    @Test func anEmojiIsShownInTheToneChosen() {
        let found = catalog([EmojiGroup(name: "All", emoji: [wave, grin])])
        #expect(found.shown(wave, tone: 0) == "👋")
        #expect(found.shown(wave, tone: 1) == "👋🏻")
        #expect(found.shown(wave, tone: 5) == "👋🏿")
        // A face has no skin, and a tone there is no such thing as is none.
        #expect(found.shown(grin, tone: 3) == "😀")
        #expect(found.shown(wave, tone: 6) == "👋")
        #expect(found.shown(wave, tone: -1) == "👋")
    }

    @Test func anEmojiInAnyOfItsFormsFindsItsChoice() {
        let heart = emoji("\u{2764}\u{FE0F}", "red heart")
        let found = catalog([EmojiGroup(name: "All", emoji: [wave, shake, heart])])
        #expect(found.choice(for: "👋🏽")?.text == "👋")
        #expect(found.choice(for: "🫱🏻‍🫲🏼")?.text == "🤝")
        // With or without the selector that asks for a picture.
        #expect(found.choice(for: "\u{2764}")?.name == "red heart")
        #expect(found.choice(for: "\u{2764}\u{FE0F}")?.name == "red heart")
        #expect(found.choice(for: "🦄") == nil)
    }

    @Test func aPictureKnowsEveryToneOfItself() {
        let found = catalog([EmojiGroup(name: "All", emoji: [wave, shake, grin])])
        #expect(found.tile(shake, tone: 2) == EmojiTile(text: "🤝🏼", name: "handshake", variants: ["🤝"] + shake.tones + shake.mixedTones))
        #expect(found.tile(grin, tone: 2) == EmojiTile(text: "😀", name: "grinning face", variants: []))
    }

    @Test func theSystemsCatalogIsUnicodesGroupsAndOnlyWhatItDraws() {
        let system = EmojiCatalog.system
        #expect(system.groups.map(\.name) == emojiLibrary().map(\.name))
        let all = system.groups.flatMap(\.emoji)
        #expect(all.count > 1_800, "\(all.count) emoji")
        for emoji in all {
            #expect(EmojiGlyphs.systemDraws(emoji.text), "\(emoji.name)")
            #expect(emoji.tones.isEmpty || emoji.tones.count == 5, "\(emoji.name)")
        }
    }

    @Test func aSearchFindsOnlyWhatCanBeDrawn() {
        let all = EmojiCatalog(draws: { _ in true })
        #expect(all.search("grinning face").first?.text == "😀")
        let some = EmojiCatalog(draws: { $0 != "😀" })
        #expect(!some.search("grinning face").contains { $0.text == "😀" })
        #expect(!some.search("grinning face").isEmpty)
        #expect(all.search("  ").isEmpty)
    }

    @Test func anythingTypedThatIsAnEmojiCanBeChosen() {
        let all = EmojiCatalog(draws: { _ in true })
        // One of the list finds itself, once.
        #expect(all.search("😀").map(\.text) == ["😀"])
        // A sign that is no emoji in Unicode's list, typed from the
        // system's panel: offered as it was typed.
        #expect(all.search("★").map(\.text) == ["★"])
        #expect(all.search(" ★ ").map(\.text) == ["★"])
        // A word is something to look for, never an icon.
        #expect(all.search("qqqzzz").isEmpty)
        #expect(!all.search("a").contains { $0.text == "a" })
        #expect(all.search("7").allSatisfy { $0.text != "7" })
        #expect(all.search("★★").isEmpty)
    }
}

struct EmojiSectionsTests {
    private let all = EmojiCatalog(draws: { _ in true })

    @Test func aNotesIconIsChosenFromWhatWasSuggestedBeforeAndEveryGroup() {
        let sections = all.sections(for: .noteIcon, recent: [], tone: 0)
        #expect(sections.map(\.title) == ["Suggested"] + emojiLibrary().map(\.name))
        // The 48 the old panel offered, in its order.
        #expect(sections[0].tiles.count == 48)
        #expect(sections[0].tiles.prefix(3).map(\.text) == ["📝", "📓", "📔"])
        #expect(sections[0].tiles.first?.name == "memo")
        #expect(sections[1].tiles.first == EmojiTile(text: "😀", name: "grinning face", variants: []))
    }

    @Test func aCalloutHasItsOwnSuggestionsAndTextHasNone() {
        #expect(all.sections(for: .calloutIcon, recent: [], tone: 0)[0].tiles.map(\.text).prefix(4) == ["💡", "📌", "⚠️", "❗"])
        #expect(all.sections(for: .calloutIcon, recent: [], tone: 0)[0].tiles.count == 12)
        #expect(all.sections(for: .text, recent: [], tone: 0).map(\.title) == emojiLibrary().map(\.name))
    }

    @Test func whatWasChosenLatelyComesFirstAsItWasChosen() {
        let sections = all.sections(for: .text, recent: ["👋🏽", "😀", "★"], tone: 5)
        #expect(sections[0].title == "Recent")
        // A tone chosen once is kept, whatever the tone is set to now. A
        // sign that is in no list is shown too, without a name.
        #expect(sections[0].tiles.map(\.text) == ["👋🏽", "😀", "★"])
        #expect(sections[0].tiles.map(\.name) == ["waving hand", "grinning face", ""])
    }

    @Test func everyGroupIsShownInTheToneChosen() {
        let people = all.sections(for: .text, recent: [], tone: 3).first { $0.title == "People & Body" }
        #expect(people?.tiles.first == EmojiTile(text: "👋🏽", name: "waving hand", variants: ["👋", "👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"]))
        // Also where it was suggested: the runner among a note's icons.
        let suggested = all.sections(for: .noteIcon, recent: [], tone: 3)[0]
        #expect(suggested.tiles.contains { $0.text == "🏃🏽" })
    }

    @Test func whatIsFoundIsOneSectionThatSaysHowMuch() {
        let found = all.found("red heart", tone: 0)
        #expect(found.kind == .found)
        #expect(found.tiles.first?.text == "❤️")
        #expect(found.title == "\(found.tiles.count) found")
        #expect(all.found("qqqzzz", tone: 0).title == "No emoji found")
        #expect(all.found("qqqzzz", tone: 0).tiles.isEmpty)
        #expect(all.found("waving hand", tone: 2).tiles.first?.text == "👋🏼")
    }

    @MainActor @Test func everySectionHasAPictureForItsButton() {
        _ = NSApplication.shared
        for section in all.sections(for: .noteIcon, recent: ["😀"], tone: 0) {
            #expect(NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil) != nil, "\(section.title): \(section.symbol)")
        }
    }
}

@MainActor
struct EmojiMemoryTests {
    @Test func theLastChosenComesFirstAndNothingIsThereTwice() {
        let memory = EmojiMemory(defaults: nil)
        for chosen in ["😀", "👋", "😀", "❤️"] { memory.note(chosen) }
        #expect(memory.recent == ["❤️", "😀", "👋"])
    }

    @Test func onlyTheLastTwentyFourAreKept() {
        let memory = EmojiMemory(defaults: nil)
        let many = emojiLibrary()[0].emoji.prefix(30).map(\.text)
        for chosen in many { memory.note(chosen) }
        #expect(memory.recent == Array(many.reversed().prefix(24)))
    }

    @Test func aToneThereIsNoSuchThingAsIsNoTone() {
        let memory = EmojiMemory(defaults: nil)
        #expect(memory.tone == 0)
        memory.tone = 4
        #expect(memory.tone == 4)
        memory.tone = 9
        #expect(memory.tone == 0)
        memory.tone = -2
        #expect(memory.tone == 0)
    }

    @Test func whatIsRememberedIsKeptInThePreferencesItIsGiven() throws {
        let name = "heracles-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let memory = EmojiMemory(defaults: defaults)
        memory.note("😀")
        memory.note("👋🏽")
        memory.tone = 3
        let again = EmojiMemory(defaults: defaults)
        #expect(again.recent == ["👋🏽", "😀"])
        #expect(again.tone == 3)
        // Something else's idea of a list is not taken for one.
        defaults.set("not a list", forKey: EmojiMemory.recentKey)
        defaults.set(12, forKey: EmojiMemory.toneKey)
        #expect(EmojiMemory(defaults: defaults).recent.isEmpty)
        #expect(EmojiMemory(defaults: defaults).tone == 0)
    }
}
