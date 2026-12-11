#!/usr/bin/env python3
"""Write the core's emoji list from Unicode's own data files.

    tools/emoji/generate.py <emoji-test.txt> <annotations/en.xml> \
        <annotationsDerived/en.xml> <CLDR release> > core/src/emoji/data.tsv

The three files are Unicode's, and are not kept in this repository:

    emoji-test.txt              https://unicode.org/Public/emoji/latest/emoji-test.txt
    annotations/en.xml          https://github.com/unicode-org/cldr  common/annotations/en.xml
    annotationsDerived/en.xml   the same repository, common/annotationsDerived/en.xml

emoji-test.txt is the list: every emoji a keyboard should offer, in
Unicode's order, with its group, its name and the Emoji version it came in
with. The CLDR files give the other words each one is found by.

What is written has one line for each emoji as a person chooses it, with
its skin tones on the same line, so that a picker shows 1,900 pictures and
not 3,900. The core reads it (core/src/emoji/mod.rs). Run this again when
Unicode publishes a new version, and `cargo test` says whether the result
still holds together.

Reads only the files it is given, and nothing from the network.
"""

import re
import sys
import unicodedata
import xml.etree.ElementTree as ElementTree

TONES = [
    "light skin tone",
    "medium-light skin tone",
    "medium skin tone",
    "medium-dark skin tone",
    "dark skin tone",
]
TONE_MODIFIERS = range(0x1F3FB, 0x1F400)
VARIATION_SELECTOR = "️"
LINE = re.compile(r"^([0-9A-F ]+?)\s*;\s*([a-z-]+)\s*#\s*(\S+)\s+E(\d+\.\d+)\s+(.+)$")


def fail(message):
    sys.exit(f"generate.py: {message}")


def read_list(path):
    """The fully qualified emoji, in order: (group, text, version, name)."""
    version = None
    date = None
    group = None
    found = []
    with open(path, encoding="utf-8") as file:
        for raw in file:
            line = raw.rstrip("\n")
            if line.startswith("# Version:"):
                version = line.split(":", 1)[1].strip()
            elif line.startswith("# Date:"):
                date = line.split(":", 1)[1].split(",")[0].strip()
            elif line.startswith("# group:"):
                group = line.split(":", 1)[1].strip()
            elif line and not line.startswith("#"):
                match = LINE.match(line)
                if not match:
                    fail(f"a line of emoji-test.txt is not in the shape expected: {line!r}")
                codes, status, _, since, name = match.groups()
                if status != "fully-qualified":
                    continue
                text = "".join(chr(int(code, 16)) for code in codes.split())
                found.append((group, text, since, name.strip()))
    if not version or not date or not found:
        fail("emoji-test.txt has no version, no date or no emoji")
    return version, date, found


def read_words(*paths):
    """The words each emoji is found by, keyed as CLDR keys them: without
    the variation selector. The first file that names an emoji wins."""
    words = {}
    for path in paths:
        for annotation in ElementTree.parse(path).getroot().iter("annotation"):
            if annotation.get("type") == "tts" or not annotation.text:
                continue
            key = annotation.get("cp")
            if key not in words:
                words[key] = [word.strip() for word in annotation.text.split("|") if word.strip()]
    return words


def without_tones(name):
    """A name with its skin tones taken out, and which tones they were."""
    if ": " not in name:
        return name, []
    head, rest = name.split(": ", 1)
    parts = rest.split(", ")
    tones = [TONES.index(part) for part in parts if part in TONES]
    kept = [part for part in parts if part not in TONES]
    return (f"{head}: {', '.join(kept)}" if kept else head), tones


def plain(text):
    """Without accents, for finding "pinata" and "cote d'ivoire"."""
    folded = unicodedata.normalize("NFKD", text)
    folded = "".join(c for c in folded if not unicodedata.combining(c))
    return folded.replace("’", "'").replace("“", "").replace("”", "")


def main():
    if len(sys.argv) != 5:
        fail("usage: generate.py <emoji-test.txt> <annotations/en.xml> <annotationsDerived/en.xml> <CLDR release>")
    version, date, found = read_list(sys.argv[1])
    words = read_words(sys.argv[2], sys.argv[3])
    cldr = sys.argv[4]

    groups = []  # (name, [entry])
    by_name = {}
    variants = []
    for group, text, since, name in found:
        if any(ord(c) in TONE_MODIFIERS for c in text):
            variants.append((text, name))
            continue
        if name in by_name:
            fail(f"two emoji are called {name!r}")
        entry = {"text": text, "name": name, "since": since, "tones": [None] * 5, "mixed": []}
        by_name[name] = entry
        if not groups or groups[-1][0] != group:
            groups.append((group, []))
        groups[-1][1].append(entry)

    for text, name in variants:
        base, tones = without_tones(name)
        entry = by_name.get(base)
        if entry is None and base.endswith(": person, person"):
            # Two people in two tones are spelled out as "kiss: person,
            # person, light skin tone, dark skin tone". They are tones of
            # plain "kiss", which has no "person, person" of its own.
            base = base[: -len(": person, person")]
            entry = by_name.get(base)
        if entry is None:
            fail(f"{name!r} is a skin tone of {base!r}, which is not in the list")
        if len(tones) == 1:
            if entry["tones"][tones[0]] is not None:
                fail(f"{base!r} has two emoji in the {TONES[tones[0]]}")
            entry["tones"][tones[0]] = text
        elif len(tones) == 2 and tones[0] != tones[1]:
            entry["mixed"].append(text)
        else:
            fail(f"{name!r} has skin tones in a shape not expected: {tones}")

    without_words = 0
    lines = []
    count = 0
    for group, entries in groups:
        lines.append(f"@group\t{group}")
        for entry in entries:
            tones = entry["tones"]
            if any(tones) and not all(tones):
                fail(f"{entry['name']!r} comes in some skin tones and not in all five")
            if entry["mixed"] and (not all(tones) or len(entry["mixed"]) != 20):
                fail(f"{entry['name']!r} has {len(entry['mixed'])} pairings of two skin tones, not 20")
            name = entry["name"]
            found_by = words.get(entry["text"].replace(VARIATION_SELECTOR, ""), [])
            if not found_by:
                without_words += 1
            extra = [word for word in dict.fromkeys(found_by) if word.lower() != name.lower()]
            if plain(name) != name:
                extra.append(plain(name))
            fields = [
                entry["text"], name, entry["since"], "|".join(extra),
                " ".join(tones) if all(tones) else "", " ".join(entry["mixed"]),
            ]
            if any("\t" in field or "\n" in field for field in fields):
                fail(f"{name!r} has a tab or a line break in it")
            lines.append("\t".join(fields))
            count += 1 + (5 if all(tones) else 0) + len(entry["mixed"])

    if count != len(found):
        fail(f"{len(found)} emoji read and {count} written")
    print("# The emoji a person can choose, from Unicode's own data. Written by")
    print("# tools/emoji/generate.py: change that, not this.")
    print("#")
    print(f"# The list: emoji-test.txt, Emoji {version}, dated {date}.")
    print(f"# The words each is found by: CLDR {cldr}, English annotations.")
    print("# Both are Unicode's, used under the Unicode License v3, which is in")
    print("# UNICODE-LICENSE.txt beside this file.")
    print("#")
    print("# A line is an emoji: itself, its name, the Emoji version it came in with,")
    print("# other words for it (| between), its five skin tones from light to dark")
    print("# (spaces between, or nothing), and for two people the twenty pairings")
    print("# of two different tones. Tabs between the six. Emoji are in Unicode's")
    print("# order, under the group they belong to.")
    print(f"@version\t{version}")
    print(f"@sequences\t{len(found)}")
    for line in lines:
        print(line)
    choices = sum(len(entries) for _, entries in groups)
    print(
        f"Emoji {version}: {len(found)} emoji as {choices} choices in {len(groups)} groups; "
        f"{without_words} have no other words in CLDR {cldr}.",
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
