# A slash menu that shows all it has, and underline

Approved by the owner on 2026-12-01. A short design.

It is the first of six pieces for the build after 0.5.0, in the order the
owner chose on 2026-12-01: this one, dragging in the sidebar, the emoji
picker, tables, links to pages and sections, attachments. Each of the
others gets a design of its own.

## Why

The owner looked in the `/` menu for collapsible headers, dividers, callouts
and quotes and did not find them, and found no underline anywhere.

Quote, Callout, Toggle and Divider have been in the menu since 0.3.0. The
menu draws 9 of its 13 rows, has no scroll bar, and does not answer the
scroll wheel, so Callout, Toggle, Divider and Code are out of sight until
the selection is walked down to them. It matches a command's title only, so
"collapsible", "header", "separator" and "line" find nothing. Underline is
not in the editor or the core at all.

## Goals

- Every command in the menu can be seen and chosen with the pointer alone,
  and it is plain without touching anything when there are more rows than
  fit.
- A block is found by the words people use for it, not only by its title.
- A heading that folds what is under it, one choice away in the menu.
- Underline wherever bold and italic are.
- Underline survives the trips other marks survive: HTML pasted or
  imported, and Markdown exported and imported back.

## Not goals

- A new kind of block. Tables, links to pages and attachments come in
  their own pieces. The menu has to have room for them.
- A heading that folds everything down to the next heading without being a
  Toggle. See Approaches.
- A typed shortcut for underline. In Markdown `__` is bold, and it stays
  bold.
- Underline in the Windows app's editor.
- Text color or highlight.

## What would make this a failure even if it works

- Every link pasted from a web page arriving underlined as well as linked.
- A note that is stored differently after this version opens and saves it
  with nothing changed by the user.
- A change in `core/src/doc/` that only this app can use. The Windows
  repository keeps those files the same as these, file for file.

## Constraints

- A stored document is in ProseMirror's shape. The mark is named
  `underline`, which is the name TipTap gives it.
- Marks are stored in one order, which the core (`MARK_ORDER` in
  `core/src/doc/html.rs`) and the app (`TextStyle.marks` in `RichText.swift`)
  both keep: link, bold, code, italic, strike. Underline goes after strike
  in both.
- A mark the editor does not know is kept as stored, in `TextStyle.other`.
  An `underline` mark already in a note becomes the real one when read, and
  is written once.
- Inline code takes no other mark, in the app (`RichText.set`) and in the
  core (`add_mark`). Underline follows that rule.
- Markdown is imported by way of HTML (`markdown_to_doc` renders it and
  calls `html_to_doc`), so `<u>` written in Markdown is read by the HTML
  rule.
- What is typed after the slash holds no space: a space closes the menu.
  So every other name for a block is one word.
- No web view and no new dependency.

## Approaches

**The menu.**

1. Draw every row. Enough for 16 rows, not for the twenty or more there
   will be once tables, links and attachments arrive, and not in a short
   pane.
2. Keep the hand-drawn view and give it a scroll position, wheel handling
   and a drawn scroll bar of its own.
3. Put the rows in a system scroll view. **Chosen**: the wheel, the
   trackpad and the scroll bar then behave as they do everywhere else on
   the Mac, and nothing about scrolling has to be written or tested here
   beyond keeping the selected row in view.

**A collapsible header.**

1. A Toggle whose first block is a heading. **Chosen**: it needs nothing
   new in the stored document, earlier versions and the Windows app read it
   for what it is, and the Toggle's view already draws it.
2. A heading that can be collapsed, hiding every block down to the next
   heading of its level, as Word does. It needs a new stored attribute that
   nothing else knows, and rules for the caret, selection and dragging
   across blocks that are hidden but not inside anything. Larger, and not
   what was asked for.

**Underline in exported Markdown**, which has no underline.

1. Write `<u>…</u>`. **Chosen**: the importer reads it back, so an export
   still imports as it was.
2. Leave it out. The export then loses formatting the note had.
3. A notation of our own, such as `++text++`. Neither other Markdown tools
   nor the importer read it.

## Decisions

The owner decided the order of the six pieces, and that these are for the
next build. The rest below are the designer's calls, for the owner to
correct.

## How it behaves

### The menu

- Up to nine rows show at once. With more, the list scrolls, and a scroll
  bar is drawn the whole time rows are hidden, not only while scrolling.
- The wheel or the trackpad over the menu scrolls the menu and not the
  page. A click chooses the row under the pointer, wherever the list is
  scrolled to.
- The keys do what they do now: ↑ and ↓ move the selection and wrap,
  Return and Tab choose, Escape closes. The selected row is always in view.
- Matching, in this order: titles that begin with what was typed, titles
  that contain it, then commands with another name that begins with it.
  "No such block" is unchanged.
- The commands, in order: Text, Heading 1 to 4, Bullet list, Numbered
  list, Task list, Quote, Callout, Toggle, Toggle heading 1 to 3, Divider,
  Code.

Other names, as a start:

| Command | Also found by |
|---|---|
| Text | paragraph, plain |
| Heading 1 to 4 | header, title, h1 to h4 |
| Bullet list | unordered, ul, dots |
| Numbered list | ordered, ol |
| Task list | todo, checkbox, checklist |
| Quote | blockquote, citation |
| Callout | note, info, tip, warning, panel |
| Toggle | collapsible, collapse, fold, expand, details |
| Toggle heading 1 to 3 | collapsible, collapse, fold, header |
| Divider | separator, line, rule, hr |
| Code | snippet, pre |

### Toggle heading

- Chosen on a block with text: the block becomes a heading of that level
  inside a new Toggle, which is open. The caret stays where it was in the
  text. What was nested under the block, if it was a list item, goes
  inside the Toggle after the heading, so it is what the Toggle folds.
- Chosen on a Quote, Callout or Toggle: it becomes a Toggle, and its first
  block, if that block has text, becomes the heading.
- The block's "Turn Into" menu lists the three as well.
- It is stored as a `toggleBlock` holding a `heading`. Nothing in the
  stored form is new.

### Underline

- ⌘U, Format ▸ Underline after Italic, and the same place in the menu on
  selected text. With nothing selected it applies to what is typed next,
  as bold does.
- Drawn as one line under the text, in the text's color.
- Not in a code block. Inline code and underline exclude each other the
  way inline code and bold do.
- From HTML (paste, file import, and Markdown import): `<u>`, `<ins>`, and
  a `text-decoration` or `text-decoration-line` style that contains
  `underline`. A style on a link, or on anything inside a link, is not
  counted, because that is how pages and Google Docs draw links. `<u>`
  inside a link is counted.
- To Markdown: `<u>…</u>` around the run, with the usual marks for bold,
  italic and strikethrough inside or outside it.
- The plain text a copy offers other apps is unchanged.

## The parts

- `macos/Sources/HeraclesApp/Editor/BlockEditorView.swift`: `SlashCommand`
  (other names, matching, three commands) and `SlashMenuView` (scrolling).
- `macos/Sources/HeraclesApp/Editor/BlockEditorController.swift`: the
  menu's keys and clicks against a scrolled list, ⌘U, the two menus.
- `macos/Sources/HeraclesApp/Editor/EditorDocument+Editing.swift`: a
  target for a toggle heading in `BlockTarget`, and `turn`.
- `macos/Sources/HeraclesApp/Editor/RichText.swift` and `EditorTheme.swift`:
  the mark, read, written and drawn.
- `macos/Sources/HeraclesApp/Commands.swift`: Format ▸ Underline.
- `core/src/doc/html.rs` and `core/src/doc/markdown.rs`: the mark in and
  out.
- Tests, written first for the model and the core as the rest of the
  editor's were: matching, `turn` into a toggle heading, the mark in
  `RichText`, ⌘U and the menu's scrolling against the real views, and in
  the core `<u>`, `<ins>`, the style, the link exception, and Markdown out
  and back.
- `CHANGELOG.md` and `docs/status.md`.

## Left to the builder

- How the scroll view is put together, and how the always-drawn scroll bar
  is got.
- The rest of the other names.
- Whether `<u>` goes inside or outside `**` in Markdown, so long as the
  round trip holds.
- Whether the Format menu gains Toggle Heading entries. It is not asked for.

## Not known

- How an underlined link looks. If the text view already underlines
  links, an underline on one changes nothing that can be seen, which is
  accepted.
