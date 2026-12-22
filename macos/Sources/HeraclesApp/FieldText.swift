/// What a field showed when the caret came, so that it writes only what the
/// person changed.
///
/// A field of the library's text (a note's title, a task's title, notes and
/// location, a column's name) used to write its text back when the caret
/// left it, if that differed from what was stored. With the caret resting
/// in a field nobody typed in, a change made elsewhere meanwhile, in
/// another window or on another Mac, was then undone by the stale text. So
/// a field remembers what it showed when the caret arrived, follows the
/// store while it is unchanged, and writes only when its text differs from
/// what it began with.
///
/// Whenever the store did not change under the field, what is written is
/// what "write it if it differs from the store" wrote before.
struct FieldText: Equatable {
    /// What the field shows.
    private(set) var shown: String
    /// What it showed when the caret arrived, or since it last wrote. `nil`
    /// with no caret in it.
    private(set) var began: String?

    init(_ stored: String) {
        shown = stored
    }

    /// The caret arrived.
    mutating func focus() {
        if began == nil { began = shown }
    }

    /// The person changed the text.
    mutating func type(_ text: String) {
        // Typing means the caret is there, whether or not the field has
        // been told yet.
        focus()
        shown = text
    }

    /// The store changed. An untouched field follows it, caret or not. A
    /// field the person changed keeps their text.
    mutating func stored(_ text: String) {
        guard let began else {
            shown = text
            return
        }
        guard shown == began else { return }
        shown = text
        self.began = text
    }

    /// Write while the caret stays, as Return in a field or a pause in
    /// typing does. Returns the text to write, or nil when the person
    /// changed nothing; the field then begins again from what it wrote.
    mutating func write() -> String? {
        guard let began, shown != began else { return nil }
        self.began = shown
        return shown
    }

    /// The caret left. Returns the text to write, or nil when the person
    /// changed nothing.
    mutating func blur() -> String? {
        defer { began = nil }
        return write()
    }
}
