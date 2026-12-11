import Foundation
import HeraclesCore

/// What an emoji is being chosen for.
enum EmojiPurpose: Sendable {
    case noteIcon, calloutIcon, text

    /// What the panels offered before they held every emoji, in the order
    /// they had it. Nobody who chose from them has to go looking.
    var suggested: [String] {
        switch self {
        case .noteIcon:
            [
                "📝", "📓", "📔", "📒", "📚", "📖", "🗒️", "📄", "📌", "📎", "🔖", "✏️",
                "💼", "📊", "📈", "🗂️", "📁", "🧾", "💡", "🎯", "✅", "⏰", "📅", "🔧",
                "🏠", "🧭", "✈️", "🚗", "🍳", "🛒", "💰", "🎁", "🎵", "🎬", "🏃", "🌱",
                "⭐", "🔥", "❤️", "⚠️", "❓", "🔒", "🚀", "🌍", "☀️", "🌙", "🧪", "🐛",
            ]
        case .calloutIcon: ["💡", "📌", "⚠️", "❗", "✅", "❓", "🔥", "⭐", "📝", "🎯", "🚀", "🐛"]
        case .text: []
        }
    }

    /// What the foot of the panel says while no emoji is pointed at.
    var prompt: String {
        switch self {
        case .noteIcon, .calloutIcon: "Choose an icon"
        case .text: "Choose an emoji"
        }
    }
}

/// One picture in the panel: what is shown and chosen, and what it is
/// called.
struct EmojiTile: Equatable, Sendable {
    var text: String
    var name: String
    /// The emoji with no skin tone, then in every tone and pairing it
    /// comes in. Empty for one that has none.
    var variants: [String]
}

/// A heading in the panel and the pictures under it.
struct EmojiSection: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case recent, suggested, found, group }

    var kind: Kind
    var title: String
    /// The symbol on the button that jumps to it.
    var symbol: String
    var tiles: [EmojiTile]
}

/// The emoji this Mac can offer: the core's list, which is Unicode's,
/// without those the system has no picture for.
struct EmojiCatalog: Sendable {
    let groups: [EmojiGroup]
    /// Every emoji and every tone of one, without the picture selector,
    /// to the choice it belongs to.
    private let choices: [String: Emoji]

    /// The catalog of this Mac. Worked out the first time it is asked for:
    /// some four thousand emoji are put to the font.
    static let system = EmojiCatalog(draws: EmojiGlyphs.systemDraws)

    init(groups: [EmojiGroup] = emojiLibrary(), draws: (String) -> Bool) {
        var kept: [EmojiGroup] = []
        var choices: [String: Emoji] = [:]
        for group in groups {
            var emoji: [Emoji] = []
            for var choice in group.emoji where draws(choice.text) {
                // Five tones or none: a menu of tones with one missing
                // would say something the panel cannot do.
                if !choice.tones.allSatisfy(draws) {
                    choice.tones = []
                    choice.mixedTones = []
                }
                choice.mixedTones = choice.mixedTones.filter(draws)
                emoji.append(choice)
                for form in [choice.text] + choice.tones + choice.mixedTones { choices[Self.plain(form)] = choice }
            }
            if !emoji.isEmpty { kept.append(EmojiGroup(name: group.name, emoji: emoji)) }
        }
        self.groups = kept
        self.choices = choices
    }

    /// Without the selector that asks for a character to be drawn as a
    /// picture, which some keyboards type and some leave out.
    private static func plain(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != "\u{FE0F}" }))
    }

    /// The choice an emoji is, or is a skin tone of.
    func choice(for text: String) -> Emoji? { choices[Self.plain(text)] }

    /// An emoji as it is shown and chosen in a skin tone: 0 for none, 1 to
    /// 5 from light to dark.
    func shown(_ emoji: Emoji, tone: Int) -> String {
        emoji.tones.indices.contains(tone - 1) ? emoji.tones[tone - 1] : emoji.text
    }

    func tile(_ emoji: Emoji, tone: Int) -> EmojiTile {
        let variants = emoji.tones.isEmpty ? [] : [emoji.text] + emoji.tones + emoji.mixedTones
        return EmojiTile(text: shown(emoji, tone: tone), name: emoji.name, variants: variants)
    }

    /// The emoji that fit what was typed, the best first: the core's
    /// search, without what this Mac cannot draw. One character typed that
    /// is in no list and is no letter or digit is offered as it was typed,
    /// so that any sign the keyboard or the system's panel can make can be
    /// chosen.
    func search(_ query: String) -> [Emoji] {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        let found = emojiSearch(query: typed).compactMap { choices[Self.plain($0.text)] }
        if found.isEmpty, typed.count == 1, let sign = typed.first, !sign.isLetter, !sign.isNumber, !sign.isASCII {
            return [Emoji(text: typed, name: "", keywords: [], since: "", tones: [], mixedTones: [])]
        }
        return found
    }

    // MARK: What the panel shows

    /// The headings and pictures of the panel when nothing is being looked
    /// for: what was chosen lately, what is suggested for this use, then
    /// every group.
    func sections(for purpose: EmojiPurpose, recent: [String], tone: Int) -> [EmojiSection] {
        var sections: [EmojiSection] = []
        if !recent.isEmpty {
            // As they were chosen: a tone picked once stays that tone.
            let tiles = recent.map { text in
                choice(for: text).map { EmojiTile(text: text, name: $0.name, variants: tile($0, tone: 0).variants) }
                    ?? EmojiTile(text: text, name: "", variants: [])
            }
            sections.append(EmojiSection(kind: .recent, title: "Recent", symbol: "clock", tiles: tiles))
        }
        let suggested = purpose.suggested.map { text in
            choice(for: text).map { tile($0, tone: tone) } ?? EmojiTile(text: text, name: "", variants: [])
        }
        if !suggested.isEmpty {
            sections.append(EmojiSection(kind: .suggested, title: "Suggested", symbol: "star", tiles: suggested))
        }
        for group in groups {
            sections.append(EmojiSection(
                kind: .group, title: group.name, symbol: Self.symbol(for: group.name),
                tiles: group.emoji.map { tile($0, tone: tone) }))
        }
        return sections
    }

    /// The one section of a search, which says how much was found.
    func found(_ query: String, tone: Int) -> EmojiSection {
        let tiles = search(query).map { tile($0, tone: tone) }
        return EmojiSection(
            kind: .found, title: tiles.isEmpty ? "No emoji found" : "\(tiles.count) found", symbol: "magnifyingglass", tiles: tiles)
    }

    /// The symbol that stands for one of Unicode's groups.
    private static func symbol(for group: String) -> String {
        switch group {
        case "Smileys & Emotion": "face.smiling"
        case "People & Body": "hand.wave"
        case "Animals & Nature": "pawprint"
        case "Food & Drink": "fork.knife"
        case "Travel & Places": "airplane"
        case "Activities": "soccerball"
        case "Objects": "lightbulb"
        case "Symbols": "number"
        case "Flags": "flag"
        // A group a later Unicode adds.
        default: "square.grid.2x2"
        }
    }
}

/// What the panel remembers between one opening and the next: what was
/// chosen lately, and the skin tone. They are the person's on this Mac and
/// not part of their notes, so they are kept in the app's preferences and
/// not in the library.
@MainActor
final class EmojiMemory {
    static let recentKey = "emojiRecent"
    static let toneKey = "emojiSkinTone"
    static let limit = 24

    /// The app's own.
    static let standard = EmojiMemory(defaults: .standard)

    private let defaults: UserDefaults?
    /// The emoji chosen lately, as they were chosen, the last first.
    private(set) var recent: [String]
    /// 0 for no skin tone, 1 to 5 from light to dark.
    var tone: Int {
        didSet {
            if !(0...5).contains(tone) { tone = 0 }
            defaults?.set(tone, forKey: Self.toneKey)
        }
    }

    /// With no preferences to keep them in, things are remembered for as
    /// long as this is held: a test, or a picture of the panel.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        recent = Array((defaults?.stringArray(forKey: Self.recentKey) ?? []).prefix(Self.limit))
        let kept = defaults?.integer(forKey: Self.toneKey) ?? 0
        tone = (0...5).contains(kept) ? kept : 0
    }

    /// An emoji was chosen.
    func note(_ emoji: String) {
        recent = Array(([emoji] + recent.filter { $0 != emoji }).prefix(Self.limit))
        defaults?.set(recent, forKey: Self.recentKey)
    }
}
