import CoreText
import Foundation

/// Whether this Mac has a picture for an emoji.
///
/// Unicode's list is newer than any system's pictures, and an emoji the
/// system has none for is drawn as a box with a question mark in it. The
/// font is asked, not the system's version: it lays the emoji out, and what
/// it knows comes out as one picture.
enum EmojiGlyphs {
    private static let fontName = "AppleColorEmoji"
    // A font is not changed once it is made, and CoreText's are read from
    // any thread.
    private nonisolated(unsafe) static let font = CTFontCreateWithName(fontName as CFString, 16, nil)
    /// How wide the font draws one emoji.
    private static let cell = width(of: "😀") ?? 0

    /// True when the emoji font draws all of `emoji`, in the room of one.
    ///
    /// A sequence the font does not know comes out as its parts side by
    /// side, so wider, or with a part in the font of last resort. Glyphs
    /// are not counted: two people in two skin tones are two glyphs, one
    /// laid over the other, and exactly one emoji wide.
    static func systemDraws(_ emoji: String) -> Bool {
        // With no emoji font to ask, nothing is known and nothing is hidden.
        guard cell > 0 else { return !emoji.isEmpty }
        guard let width = width(of: emoji) else { return false }
        return width > 0 && width <= cell * 1.05
    }

    /// How wide the emoji font lays `text` out, or `nil` when any of it
    /// falls to another font or there is nothing to draw.
    private static func width(of text: String) -> Double? {
        guard !text.isEmpty else { return nil }
        let attributes = [kCTFontAttributeName: font] as CFDictionary
        guard let attributed = CFAttributedStringCreate(nil, text as CFString, attributes) else { return nil }
        let line = CTLineCreateWithAttributedString(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else { return nil }
        for run in runs {
            guard CTRunGetGlyphCount(run) > 0 else { return nil }
            let key = Unmanaged.passUnretained(kCTFontAttributeName).toOpaque()
            guard let value = CFDictionaryGetValue(CTRunGetAttributes(run), key) else { return nil }
            let used = Unmanaged<CTFont>.fromOpaque(value).takeUnretainedValue()
            guard CTFontCopyPostScriptName(used) as String == fontName else { return nil }
        }
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
}
