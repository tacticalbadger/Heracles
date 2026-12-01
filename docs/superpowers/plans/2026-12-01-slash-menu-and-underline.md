# Slash Menu and Underline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The `/` menu shows and finds every block it has, offers a heading that folds, and the editor and the core know underline.

**Architecture:** The core learns one more mark in its HTML reader and its Markdown writer. The app's text model, theme and commands learn the same mark. `turn` gains one target that wraps a heading in a Toggle. The slash menu's rows move into a system scroll view inside the view that is there now, so the editor keeps talking to `SlashMenuView` as it does.

**Tech Stack:** Rust (`core/`, `cargo test`), Swift 6 with AppKit and Swift Testing (`macos/`, `swift test`). No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-01-slash-menu-and-underline-design.md`

## Global Constraints

- The stored mark is named `underline`.
- Marks are stored in the order link, bold, code, italic, strike, underline, in the core (`MARK_ORDER`) and the app (`TextStyle.marks`) alike.
- Inline code takes no other mark, underline included.
- Every other name for a slash command is one lowercase word.
- A note opened and saved with nothing changed is stored as it was.
- Nothing in `core/src/doc/` may depend on the Mac app.
- No web view, no new dependency.
- Swift commands need Xcode named: prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. After a change in `core/`, run `macos/build-core.sh --host-only` before any `swift test`.
- Commit messages follow the repository's form (`feat(macos): …`, `feat(core): …`, `docs: …`) and end with `Co-Authored-By: Claude <noreply@anthropic.com>`.

## Review Focus

1. A paragraph that is underlined from its first character, exported to Markdown, must import back as a paragraph and not as raw HTML. Test in Task 1.
2. The menu scrolled to its end, and then a letter typed that leaves fewer rows: the list must come back into range with the selected row in view, not show an empty box. Test in Task 6.
3. A `text-decoration` that names two lines (`underline line-through`) gives both marks. Test in Task 1.
4. Toggle heading chosen on a closed Toggle, on a code block, and on a list item with blocks under it: the result is open, the code's text is kept, and the nested blocks are inside. Tests in Task 4.
5. ⌘U inside inline code or in a code block does nothing. Test in Task 3.

---

### Task 1: The core reads and writes underline

**Files:**
- Modify: `core/src/doc/html.rs` (`MARK_ORDER`, `marks_for_element`), `core/src/doc/markdown.rs` (`inline`), `core/src/doc/mod.rs` (the comment on `Mark`)
- Test: `core/tests/doc_html.rs`, `core/tests/doc_markdown.rs`

**Interfaces:**
- Produces: text nodes carrying `{"type": "underline"}`, ordered after `strike`. Markdown that writes an underlined run as `<u>…</u>`.

- [ ] **Step 1: Write the failing tests in `core/tests/doc_html.rs`**

```rust
fn marks_of(html: &str) -> Vec<Vec<String>> // the mark names of each text node of the first block, in order

#[test]
fn underline_comes_from_its_tags_and_from_a_style() {
    let html = r#"<p><u>a</u>-<ins>b</ins>-<span style="text-decoration: underline">c</span>-<span style="text-decoration-line: underline line-through">d</span></p>"#;
    // a, b, c: ["underline"]; d: ["strike", "underline"]; each "-": []
}

#[test]
fn the_underline_a_page_draws_under_a_link_is_not_a_mark() {
    let html = r#"<p><a href="https://a.example" style="text-decoration:underline">x</a> <a href="https://b.example"><span style="text-decoration:underline">y</span></a> <a href="https://c.example"><u>z</u></a></p>"#;
    // x: ["link"]; y: ["link"]; z: ["link", "underline"]
}

#[test]
fn underline_is_ordered_last_and_code_excludes_it() {
    // <u><s><strong>x</strong></s></u>  → ["bold", "strike", "underline"]
    // <u><code>y</code></u>             → ["code"]
}
```

- [ ] **Step 2: Write the failing tests in `core/tests/doc_markdown.rs`**

```rust
#[test]
fn underline_is_written_as_html_and_read_back() {
    assert_eq!(markdown_of("<p>plain <u>under</u> <u><strong>both</strong></u></p>"), "plain <u>under</u> <u>**both**</u>");
    // blocks(that markdown) has "under" with [underline] and "both" with [bold, underline]
    assert_eq!(markdown_of("<p>a<u> </u>b</p>"), "a b");
}

#[test]
fn a_wholly_underlined_line_is_still_a_paragraph() {
    assert_eq!(markdown_of("<p><u>All of it</u></p>"), "<u>All of it</u>");
    // blocks("<u>All of it</u>") == one paragraph, one text node "All of it" with [underline]
}
```

- [ ] **Step 3: Run them and see them fail**

Run: `cargo test --test doc_html underline; cargo test --test doc_markdown underlin`
Expected: FAIL, the marks are missing.

- [ ] **Step 4: Implement**

In `html.rs`: add `"underline"` to the end of `MARK_ORDER`; in `marks_for_element`, `"u" | "ins"` add the mark; after the strike rule, a `text-decoration` or `text-decoration-line` value containing `underline` adds it unless the element is an `a` or the marks already hold a link. In `markdown.rs` `inline`: a run with underline and without code is wrapped in `<u>` and `</u>`, outside the strike and emphasis markers and inside the leading and trailing spaces; a run that is only spaces is written bare, as now. Update the comment on `Mark` in `mod.rs`.

- [ ] **Step 5: Run the core's tests**

Run: `cargo test`
Expected: PASS, every suite.

- [ ] **Step 6: Commit** — `feat(core): underline, from HTML and to Markdown`

### Task 2: The app's text model and theme know underline

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/RichText.swift`, `macos/Sources/HeraclesApp/Editor/EditorTheme.swift`
- Test: `macos/Tests/HeraclesAppTests/RichTextTests.swift`, `macos/Tests/HeraclesAppTests/EditorControllerTests.swift` (`EditorThemeTests`)

**Interfaces:**
- Produces: `TextMark.underline`; `TextStyle.underline: Bool`, with `init(bold:italic:strike:underline:code:link:other:)`; the test helper `shape(_: RichText)` prints `u` after `s`.

- [ ] **Step 1: Write the failing tests**

In `RichTextTests.swift`, add `if span.style.underline { marks += "u" }` after the strike line of `shape`, then:

```swift
@Test func underlineIsReadAndWrittenAfterStrike() {
    let stored = json(#"[{"type":"text","text":"x","marks":[{"type":"strike"},{"type":"underline"}]}]"#)
    #expect(shape(RichText(inline: stored)) == "[su:x]")
    #expect(RichText(inline: stored).inlineJSON == stored)
}

@Test func anUnderlineAlreadyStoredIsTheRealOneAndIsWrittenOnce() {
    let stored = json(#"[{"type":"text","text":"x","marks":[{"type":"underline"},{"type":"highlight"}]}]"#)
    let text = RichText(inline: stored)
    #expect(text.spans[0].style.underline)
    #expect(text.spans[0].style.other.count == 1)
    #expect(text.inlineJSON == stored)
}

@Test func codeAndUnderlineExcludeEachOther() {
    var text = RichText("word")
    text.set(.underline, true, in: 0..<4)
    #expect(shape(text) == "[u:word]")
    text.set(.code, true, in: 0..<4)
    #expect(shape(text) == "[c:word]")
    text.set(.underline, true, in: 0..<4)
    #expect(shape(text) == "[c:word]")
}
```

In `EditorThemeTests`:

```swift
@Test func underlineShowsAsALineAndSurvivesTheTextView() {
    var block = p("a", "plain under")
    block.text.set(.underline, true, in: 6..<11)
    let shown = EditorTheme.attributedString(for: block)
    #expect(shown.attribute(.underlineStyle, at: 6, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
    #expect(shown.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil)
    #expect(EditorTheme.richText(from: shown) == block.text)
}
```

- [ ] **Step 2: Run and see them fail** — `swift test --package-path macos --filter 'RichTextTests|EditorThemeTests'`. Expected: does not compile, `underline` is unknown.

- [ ] **Step 3: Implement** the mark in `TextMark`, `TextStyle` (stored property, `init`, subscript, `init(marks:)`, `marks` after strike) and `EditorTheme.attributes(for:in:)` (`.underlineStyle`, single).

- [ ] **Step 4: Run and see them pass** — same command. Expected: PASS.

- [ ] **Step 5: Commit** — `feat(macos): underline in the editor's text and how it is drawn`

### Task 3: ⌘U and the menus

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/BlockEditorController.swift` (the command-key switch, `textView(_:menu:for:at:)`), `macos/Sources/HeraclesApp/Commands.swift`, `macos/Sources/HeraclesApp/WindowCheck.swift`
- Test: `macos/Tests/HeraclesAppTests/EditorControllerTests.swift` (`EditorShortcutTests`)

**Interfaces:**
- Consumes: `TextMark.underline` from Task 2.

- [ ] **Step 1: Write the failing test**

```swift
@Test func commandUUnderlinesAndLeavesCodeAlone() {
    // p("a", "Hello world"), select 0..<5, send ⌘U the way the text view does
    //   → "[u:Hello][ world]", selection "a|0-5"; again → "[Hello world]"
    // caret at 11, ⌘U, type "!!" → "[Hello world][u:!!]"
    // with "world" (6..<11) marked code, select it, ⌘U → still "[Hello ][c:world]"
    // code("c", "let x"), caret in it, ⌘U → document unchanged
}
```

Send the key through the same entry the text view uses for command keys (the function that holds `case ("b", [.command])`), with an `NSEvent` whose characters are `u` and whose flags are `.command`.

- [ ] **Step 2: Run and see it fail** — `swift test --package-path macos --filter EditorShortcutTests`. Expected: FAIL, nothing is underlined.

- [ ] **Step 3: Implement**: `case ("u", [.command]): toggle(.underline)`; "Underline" after "Italic" in the selected-text menu; `Button("Underline") { format(.mark(.underline)) }.keyboardShortcut("u")` after Italic in the Format menu; in `WindowCheck`, a check `"Format has Underline"` beside `"Format has Divider"`.

- [ ] **Step 4: Run and see it pass** — `swift test --package-path macos --filter 'EditorShortcutTests|WindowCheckTests'`. Expected: PASS.

- [ ] **Step 5: Commit** — `feat(macos): Underline in the Format menu, with Command-U`

### Task 4: A toggle heading

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/EditorDocument+Editing.swift` (`BlockTarget`, `turn`), `macos/Sources/HeraclesApp/Editor/BlockEditorController.swift` (`showBlockMenu`)
- Test: `macos/Tests/HeraclesAppTests/EditorDocumentTests.swift` (`TurnIntoTests`)

**Interfaces:**
- Produces: `BlockTarget.toggleHeading(Int)`, the level being 1 to 3 where it is offered.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func aToggleHeadingIsAHeadingInsideANewToggle() {
    var result = edit(doc(p("a", "Text"))) { $0.turn("a", into: .toggleHeading(2), ids: &$1) }
    #expect(result.outline == "toggle#n1\n  h2#a Text")
    #expect(result.selection == "a|0")
    // What was nested under a list item is what the toggle folds.
    result = edit(doc(bullet("a", "A", [bullet("b", "B")]), p("z"))) { $0.turn("a", into: .toggleHeading(1), ids: &$1) }
    #expect(result.outline == "toggle#n1\n  h1#a A\n  bullet#b B\np#z")
    result = edit(doc(code("a", "let x"))) { $0.turn("a", into: .toggleHeading(3), ids: &$1) }
    #expect(result.outline == "toggle#n1\n  h3#a let x")
}

@Test func aToggleHeadingKeepsOnlyAHeadingsAttributes() {
    // todo("a", "T", checked: true) → after .toggleHeading(2):
    // blocks[0].children[0].attrs == ["level": .number(2)], .paragraphID == nil
}

@Test func aContainerBecomesAToggleWithItsFirstBlockAsTheHeading() {
    var result = edit(doc(quote("q", [p("a", "A"), p("b", "B")]))) { $0.turn("q", into: .toggleHeading(2), ids: &$1) }
    #expect(result.outline == "toggle#q\n  h2#a A\n  p#b B")
    #expect(result.selection == "a|0")
    // A closed toggle comes out open.
    result = edit(doc(toggle("t", open: false, [p("a", "A")]))) { $0.turn("t", into: .toggleHeading(1), ids: &$1) }
    #expect(result.outline == "toggle#t\n  h1#a A")
    // A first block with no text is left as it is.
    result = edit(doc(quote("q", [divider("d"), p("a", "A")]))) { $0.turn("q", into: .toggleHeading(1), ids: &$1) }
    #expect(result.outline == "toggle#q\n  divider#d\n  p#a A")
}
```

- [ ] **Step 2: Run and see them fail** — `swift test --package-path macos --filter TurnIntoTests`. Expected: does not compile.

- [ ] **Step 3: Implement** the case and its branches in `turn`. A row of columns and a column still answer `.none`. In `showBlockMenu`, add "Toggle Heading 1" to "Toggle Heading 3" after "Toggle".

- [ ] **Step 4: Run and see them pass** — `swift test --package-path macos --filter 'TurnIntoTests|EditorBlockActionTests'`. Expected: PASS.

- [ ] **Step 5: Commit** — `feat(macos): a toggle heading, a heading that folds what is under it`

### Task 5: Commands found by other names

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/BlockEditorView.swift` (`SlashCommand`)
- Create: `macos/Tests/HeraclesAppTests/SlashMenuTests.swift`
- Modify: `macos/Tests/HeraclesAppTests/EditorControllerTests.swift` (`theSlashMenuTurnsTheBlockIntoWhatIsChosen`)

**Interfaces:**
- Consumes: `BlockTarget.toggleHeading(Int)` from Task 4.
- Produces: `SlashCommand.otherNames: [String]`; `SlashCommand.all` with 16 commands; `SlashCommand.matching(_:)` with the same signature.

- [ ] **Step 1: Write the failing tests** in a `struct SlashCommandTests`

```swift
@Test func theCommandsInOrder() {
    #expect(SlashCommand.all.map(\.title) == [
        "Text", "Heading 1", "Heading 2", "Heading 3", "Heading 4", "Bullet list", "Numbered list", "Task list",
        "Quote", "Callout", "Toggle", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3", "Divider", "Code",
    ])
}

@Test func aBlockIsFoundByItsOtherNames() {
    let toggles = ["Toggle", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3"]
    #expect(titles("collapsible") == toggles)
    #expect(titles("fold") == toggles)
    #expect(titles("separator") == ["Divider"])
    #expect(titles("line") == ["Divider"])
    #expect(titles("header") == ["Heading 1", "Heading 2", "Heading 3", "Heading 4", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3"])
    #expect(titles("H1") == ["Heading 1"])
    #expect(titles("zzz").isEmpty)
}

@Test func titlesComeBeforeOtherNames() {
    #expect(titles("li") == ["Bullet list", "Numbered list", "Task list", "Divider"])
    #expect(titles("hea") == ["Heading 1", "Heading 2", "Heading 3", "Heading 4", "Toggle heading 1", "Toggle heading 2", "Toggle heading 3"])
}

@Test func everyOtherNameIsOneLowercaseWord() { /* no space, equal to its lowercased self, none empty */ }
```

and in a `@MainActor struct SlashMenuEditingTests`:

```swift
@Test func theMenuMakesAToggleHeading() {
    // EditorHarness(p("a")), caret a|0, type "/fold", moveDown twice, Return
    //   → outline "toggle#n1\n  h2#a", selection "a|0", menu hidden
}
```

Change the expectation at `/hea` in `theSlashMenuTurnsTheBlockIntoWhatIsChosen` to the seven titles above. The test still chooses Heading 2.

- [ ] **Step 2: Run and see them fail** — `swift test --package-path macos --filter 'SlashCommandTests|SlashMenuEditingTests|EditorShortcutTests'`.

- [ ] **Step 3: Implement.** Other names, exactly:

| Command | `otherNames` |
|---|---|
| Text | paragraph, plain |
| Heading N | header, title, hN |
| Bullet list | unordered, ul, dots |
| Numbered list | ordered, ol |
| Task list | todo, checkbox, checklist |
| Quote | blockquote, citation |
| Callout | note, info, tip, warning, panel |
| Toggle | collapsible, collapse, fold, expand, details |
| Toggle heading N | collapsible, collapse, fold, header |
| Divider | separator, line, rule, hr |
| Code | snippet, pre |

Toggle heading N: detail "A heading that folds", symbol `chevron.right.circle`. `matching` answers titles that begin with the query, then titles that contain it, then commands not yet listed with an other name that begins with it, each group in the order of `all`.

- [ ] **Step 4: Run and see them pass** — same command. Expected: PASS.

- [ ] **Step 5: Commit** — `feat(macos): slash commands found by other names, and toggle headings among them`

### Task 6: A menu that scrolls

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/BlockEditorView.swift` (`SlashMenuView`)
- Test: `macos/Tests/HeraclesAppTests/SlashMenuTests.swift`

**Interfaces:**
- Consumes: `SlashCommand.all` from Task 5.
- Produces, on `SlashMenuView`, with `choose`, `items`, `selected` and `fittingSize` kept as they are: `let scrollView: NSScrollView` holding the rows; `var visibleTitles: [String]`, the titles of the rows at least half in view, top first; `var showsScrollBar: Bool`.

- [ ] **Step 1: Write the failing tests** in a `@MainActor struct SlashMenuScrollingTests`

```swift
@Test func nineRowsShowAndAScrollBarSaysThereAreMore() {
    // type "/" → menu.frame.height == 9 * 30 + 8; menu.showsScrollBar
    // menu.scrollView.scrollerStyle == .legacy
    // menu.visibleTitles == Array(SlashCommand.all.map(\.title).prefix(9))
}

@Test func aListThatFitsHasNoScrollBar() {
    // type "/hea" → 7 rows: frame.height == 7 * 30 + 8, !menu.showsScrollBar, visibleTitles.count == 7
}

@Test func theSelectedRowIsAlwaysInView() {
    // type "/", moveUp (wraps to the last) → visibleTitles.last == "Code"; moveDown (wraps to the first) → visibleTitles.first == "Text"
}

@Test func aClickChoosesTheRowUnderThePointerWhereverTheListIsScrolledTo() {
    // type "/", scroll the rows down by 5 * 30 → visibleTitles.first == "Bullet list"
    // mouse down at the middle of the menu's first visible row → outline "bullet#a"
}

@Test func theWheelOverTheMenuIsTheMenus() {
    // type "/" → the view the page's window finds at the menu's middle is inside menu.scrollView
}

@Test func whenTheListShrinksItComesBackIntoRange() {
    // type "/", moveUp (the end of the list), type "c" → 8 rows, no scroll bar,
    // visibleTitles.first == "Callout", and the selected title is in visibleTitles
}
```

- [ ] **Step 2: Run and see them fail** — `swift test --package-path macos --filter SlashMenuScrollingTests`.

- [ ] **Step 3: Implement.** `SlashMenuView` keeps its rounded background and shadow, and holds an `NSScrollView` (no border, no background, vertical scroller only, `scrollerStyle = .legacy`, the scroller shown exactly when `items.count > maxRows`) whose document view draws the rows and takes the clicks. `maxRows` stays 9 and `rowHeight` 30. Setting `selected` scrolls that row into view; setting `items` resizes the rows and brings the scroll position back into range.

- [ ] **Step 4: Run every Swift test** — `swift test --package-path macos`. Expected: PASS.

- [ ] **Step 5: Commit** — `fix(macos): the slash menu scrolls, so every block in it can be reached`

### Task 7: Say what changed, and check the built app

**Files:**
- Modify: `CHANGELOG.md` (an `[Unreleased]` section above 0.5.0), `docs/status.md`

- [ ] **Step 1:** `CHANGELOG.md`: under Added, underline and toggle headings; under Fixed, the slash menu that hid its last rows and found blocks by title only. `docs/status.md`: the test counts, underline among the editor's marks, and a line under "Not verified" that none of this has been used by hand.
- [ ] **Step 2:** Run `cargo test`, `macos/build-core.sh --host-only`, `swift test --package-path macos`. Expected: PASS, and the counts written in Step 1 match.
- [ ] **Step 3:** Run `macos/build-app.sh --host-only`, then `build/Heracles.app/Contents/MacOS/Heracles --self-test`, then the app's `--snapshot`, and look at `editor-menu` to see the menu drawn with its rows. Run `macos/window-check.sh`. Expected: each passes; say plainly which could not be run from this shell.
- [ ] **Step 4: Commit** — `docs: record the slash menu's fix, toggle headings and underline`
