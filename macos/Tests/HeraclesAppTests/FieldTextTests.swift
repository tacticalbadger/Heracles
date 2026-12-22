import Testing

@testable import HeraclesApp

/// A field writes only what the person changed in it: what it showed when
/// the caret came is remembered, and an untouched field follows the store.
struct FieldTextTests {
    @Test func anUntouchedFieldWritesNothingWhenTheCaretLeaves() {
        var field = FieldText("Garden plan")
        field.focus()
        let written = field.blur()
        #expect(written == nil)
        #expect(field.shown == "Garden plan")
        #expect(field.began == nil)
    }

    @Test func anUntouchedFieldFollowsTheStoreEvenWithTheCaretInIt() {
        var field = FieldText("A's title")
        field.focus()
        field.stored("B's title")
        #expect(field.shown == "B's title")
        let written = field.blur()
        #expect(written == nil)
        #expect(field.shown == "B's title")
    }

    @Test func aFieldWithNoCaretFollowsTheStore() {
        var field = FieldText("Garden plan")
        field.stored("Garden plans")
        #expect(field.shown == "Garden plans")
        let written = field.blur()
        #expect(written == nil)
    }

    @Test func whatThePersonTypedIsWritten() {
        var field = FieldText("Garden plan")
        field.focus()
        field.type("Garden plan for May")
        let written = field.blur()
        #expect(written == "Garden plan for May")
        #expect(field.shown == "Garden plan for May")
    }

    @Test func whatThePersonTypedIsKeptWhenTheStoreChanges() {
        var field = FieldText("Garden plan")
        field.focus()
        field.type("Garden plan for May")
        field.stored("Vegetable garden")
        #expect(field.shown == "Garden plan for May")
        let written = field.blur()
        #expect(written == "Garden plan for May")
    }

    @Test func typingBackToWhatItWasWritesNothing() {
        var field = FieldText("Garden plan")
        field.focus()
        field.type("Garden pla")
        field.type("Garden plan")
        let written = field.blur()
        #expect(written == nil)
    }

    @Test func afterWritingTheFieldBeginsAgainFromWhatItWrote() {
        var field = FieldText("Shed")
        field.focus()
        field.type("Shed roof")
        let first = field.write()
        #expect(first == "Shed roof")
        #expect(field.began == "Shed roof")
        // Nothing typed since: nothing more to write, now or as the caret leaves.
        let again = field.write()
        #expect(again == nil)
        // The store now holds what was written, and then changes elsewhere:
        // the field, untouched since, follows it.
        field.stored("Shed roof felt")
        #expect(field.shown == "Shed roof felt")
        let left = field.blur()
        #expect(left == nil)
    }

    @Test func aFieldThatWroteNothingShowsWhatTheStoreHolds() {
        var field = FieldText("Garden plan")
        field.focus()
        field.type("Garden plans")
        field.stored("Vegetable garden")
        field.type("Garden plan")
        let written = field.blur()
        #expect(written == nil)
        #expect(field.shown == "Vegetable garden")
    }

    @Test func aWriteThatDidNotTakeIsTriedAgainWhenTheCaretLeaves() {
        var field = FieldText("Shed")
        field.focus()
        field.type("Shed roof")
        let first = field.write()
        #expect(first == "Shed roof")
        // The store never came to hold it: the write failed.
        let left = field.blur()
        #expect(left == "Shed roof")
        // Still not held: tried again the next time the caret leaves.
        field.focus()
        let again = field.blur()
        #expect(again == "Shed roof")
    }

    @Test func aWriteTheStoreTookIsNotWrittenAgain() {
        var field = FieldText("Shed")
        field.focus()
        field.type("Shed roof")
        let first = field.write()
        #expect(first == "Shed roof")
        field.stored("Shed roof")
        let left = field.blur()
        #expect(left == nil)
        #expect(field.shown == "Shed roof")
    }

    @Test func typingBeforeTheFieldIsToldOfTheCaretIsStillWritten() {
        var field = FieldText("Shed")
        field.type("Shed door")
        let written = field.blur()
        #expect(written == "Shed door")
    }

    @Test func whenTheStoreStaysAsItWasTheFieldWritesWhatItWroteBefore() {
        // The old rule: write when the text differs from what is stored.
        let cases: [(stored: String, typed: [String])] = [
            ("Shed", []), ("Shed", ["Shed door"]), ("Shed", ["She", "Shed"]), ("", ["Plan"]), ("Plan", [""]),
        ]
        for (stored, typed) in cases {
            var field = FieldText(stored)
            field.focus()
            for text in typed { field.type(text) }
            let shown = field.shown
            let written = field.blur()
            #expect(written == (shown != stored ? shown : nil))
        }
    }
}
