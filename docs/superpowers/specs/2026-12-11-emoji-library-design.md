# Every emoji, and one in the text

Asked for by the owner on 2026-12-11, with two pictures: the icon panel
over a note's title, and the menu a right-click brings up on text. "The
ability to choose emojis as shown in the screenshot is limited. That needs
to be a full unicode emoji library that will work cross platform." And:
"there is no way to add an emoji to a note from the right-click formatting
menu".

The owner wants features built and not walked through questions first, so
this was not put to them before it was built. A short design. The calls in
it are the designer's, for the owner to correct.

## Why

A note's icon is chosen from 48 emoji the app lists, a callout's from 12.
Any other has to be typed into a field marked "Or type one", which means
knowing the system's own emoji panel and its shortcut. In the text of a
note there is no way in at all except that panel.

Both lists were written into the Mac app. The Windows app, which is built
over the same core, has lists of its own.

## Goals

- Every emoji Unicode lists can be chosen, by looking or by typing a word.
- One list, in the core, so that the Windows app can offer the same one.
- What is chosen is a standard Unicode sequence: any platform stores it and
  reads it back, and any that has a picture for it draws it.
- The same panel for a note's icon, a callout's icon, and the text.
- A right-click on text offers it, and the emoji goes where the click was.
- Nothing that could be chosen before is harder to reach than it was.

## Not goals

- Emoji in any language but English. The names and the words are CLDR's
  English ones.
- Typing `:smile:` to get an emoji.
- A place for emoji in the slash menu. It is a menu of blocks.
- Replacing the system's Emoji & Symbols panel, which stays in Edit.
- Pictures of the app's own. Each platform draws emoji in its own font.

## What would make this a failure even if it works

- A panel of boxes with question marks in them: emoji the system has no
  picture for, offered anyway.
- A list that is somebody's selection again, only longer.
- An emoji that lands somewhere other than where the person pointed, or
  that replaces a word they never selected.
- A panel that is slow to open or to scroll with 1,900 pictures in it.

## Approaches

1. **The system's own panel** (`orderFrontCharacterPalette`). No list to
   keep. But it is the Mac's and nothing on Windows is like it; it types
   into whatever has the keyboard, so it cannot set an icon; and it is
   already there, in Edit, and was not what was asked for.
2. **A longer list written into the app.** What there is now, with more in
   it. Still a selection, still the Mac's alone, and out of date with the
   next Unicode version.
3. **Unicode's own list, in the core, and a panel of the app's own over
   it.** **Chosen.** `emoji-test.txt` is the list keyboards are built
   from: every emoji, its group, its name, and the version it came in
   with. A script turns it into one file the core reads.

## The list

`tools/emoji/generate.py` reads three of Unicode's files, which are not
kept in the repository, and writes `core/src/emoji/data.tsv`, which is:

- `emoji-test.txt`, Emoji 18.0: 3,963 emoji in nine groups.
- CLDR 49's English annotations: the other words each is found by
  ("happy" for the grinning face).

Calls made in it:

- **A choice is an emoji without a skin tone**, and its tones ride on it:
  five, light to dark, and for two people the twenty pairings of two
  different tones. 3,963 emoji are 1,923 choices. A panel of 3,963 would
  be mostly the same hands six times.
- **Whose tone a pairing is, is read from its name.** A handshake in two
  tones is spelled as two hands and a kiss in two tones as "person,
  person"; by name each is still the handshake's and the kiss's.
- **The parts are left out**: a skin tone or a hair colour by itself,
  Unicode's Component group.
- **The Unicode License v3 notice is kept beside the data**
  (`core/src/emoji/UNICODE-LICENSE.txt`). It covers Unicode's data and
  nothing else in the repository.

The core (`core/src/emoji/mod.rs`) gives the groups, and a search: every
word typed has to begin a word of the name or one of the other words;
names that begin with what was typed come first, then names, then other
words, in Unicode's order. An emoji typed finds itself, and one in a skin
tone finds its choice. The search is in the core so that both apps find
the same things.

## Which emoji a system can draw

The list is newer than any system's pictures: on the Mac this was built
on, macOS 27.0.1, 19 of the 3,963 have none. The core says which version
each emoji came in with, and leaves the question to the platform.

The Mac app does not go by version. It asks the emoji font to lay each one
out, and keeps those that come out as one picture: every glyph from the
emoji font, and the whole no wider than one emoji. A sequence the font
does not know comes out as its parts side by side, or in the font of last
resort. (Two people in two tones are two glyphs, one over the other, and
exactly one emoji wide: counting glyphs would have dropped 396 emoji the
Mac draws well.)

## The panel

One panel (`macos/Sources/HeraclesApp/Emoji/`), an AppKit view controller,
for all three uses:

- A search field, which has the keyboard when the panel opens. Return
  takes the first emoji found. ↓ goes into the pictures, where the arrow
  keys move and Return or Space chooses.
- A menu of skin tones. The choice is remembered, and every emoji that has
  tones is shown and chosen in it.
- The pictures, eight to a row, under headings: Recent (the last 24
  chosen), Suggested, then Unicode's nine groups. A row of buttons jumps
  to each.
- A right-click on a picture offers every tone of it, and for two people
  every pairing, whatever the menu is set to.
- The name of the emoji under the pointer, at the foot.
- Remove, for a note's icon when it has one.

Calls made in it:

- **Suggested is what the old panels offered**: the 48 for a note, the 12
  for a callout, in their old order. Nobody who chose from them has to go
  looking.
- **Anything typed that is an emoji can be chosen**, in the list or not,
  as "Or type one" allowed. Letters cannot be an icon any more: the field
  is a search now, and a word is something to look for.
- **The pictures are a collection view of the system's**, so only those in
  sight are made, and the keyboard and VoiceOver get what it gives.
- **Recent and the tone are kept in the app's preferences**, not in the
  library. They are the person's on this Mac, not part of their notes.

## In the text

- **Insert Emoji…** in the menu a right-click brings up, also in a code
  block, and **Emoji…** in the Format menu.
- **It goes where the click was.** A right-click selects the word under
  it, which the person did not ask for, and an emoji must not replace that
  word. So the selection is noted before the click changes it: if the
  click was inside text the person had selected, the emoji replaces that,
  as typing would. Otherwise it goes where a plain click there would have
  put the caret.
- **From the Format menu it goes at the caret**, or replaces the
  selection.
- It is typed as the keyboard would type it, so it is one step to undo and
  takes the style of the text around it.

## The Windows app

The core's part depends on nothing of this app: `core/src/emoji/` and its
test can be taken as they are. The binding gains four functions and two
records.

## What cannot be checked here

Nothing that built this can move a mouse. The right-click is put to the
text view as an event of the tests' own, which shows what the text view
does with its selection and where the emoji would go. Not seen: the panel
opening under a real pointer, its scrolling under a trackpad, and how it
looks on macOS 14 or 15, whose emoji fonts are older.
