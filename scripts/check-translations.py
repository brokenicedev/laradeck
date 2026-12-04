#!/usr/bin/env python3
"""Lists the `tr("…")` / `trCount(one:other:)` keys of TestDeck that have no Italian translation
(and the translations no longer used). Exit code 1 when something is missing.

    scripts/check-translations.py [--keys]   # --keys prints every key, one JSON string per line
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = [ROOT / "TestDeck", ROOT / "Packages/TestDeckKit/Sources"]
DICTIONARY = ROOT / "TestDeck/App/Localization/ItalianStrings.swift"
# DeckKit's own translations also apply (the app's win for the same key).
KIT_DICTIONARY = ROOT.parent / "DeckKit/Sources/DeckLocalization/KitItalianStrings.swift"
LITERAL = r'"((?:[^"\\]|\\.)*)"'
CALLS = [re.compile(r'\btr\(\s*' + LITERAL), re.compile(r'\bone:\s*' + LITERAL), re.compile(r'\bother:\s*' + LITERAL)]
# Keys whose English text is used as is (product names, symbols).
UNTRANSLATED = re.compile(r"^[^A-Za-z]*$")


def keys():
    found = {}
    for base in SOURCES:
        for path in base.rglob("*.swift"):
            if path.parent == DICTIONARY.parent:
                continue
            text = path.read_text(encoding="utf-8")
            for call in CALLS:
                for m in call.finditer(text):
                    found.setdefault(m.group(1), f"{path.relative_to(ROOT)}:{text.count(chr(10), 0, m.start()) + 1}")
    return found


def placeholder_mismatches():
    """Translations whose {1}, {2}… differ from their key's."""
    text = DICTIONARY.read_text(encoding="utf-8")
    pairs = re.findall(r'^\s*' + LITERAL + r'\s*:\s*' + LITERAL, text, re.M)
    marks = lambda t: sorted(re.findall(r"\{\d+\}", t))
    return [(k, v) for k, v in pairs if marks(k) != marks(v)]


def translated():
    def read(path):
        return set(re.findall(r'^\s*' + LITERAL + r'\s*:', path.read_text(encoding="utf-8"), re.M)) if path.exists() else set()
    return read(DICTIONARY), read(KIT_DICTIONARY)


def main():
    found = keys()
    if "--keys" in sys.argv:
        for k in sorted(found):
            print(json.dumps(k, ensure_ascii=False))
        return 0
    have, kit = translated()
    missing = sorted(k for k in found if k not in have and k not in kit and not UNTRANSLATED.match(k))
    unused = sorted(have - set(found))
    for k in missing:
        print(f"missing  {found[k]}: \"{k}\"")
    for k in unused:
        print(f"unused   \"{k}\"")
    wrong = placeholder_mismatches()
    for k, v in wrong:
        print(f"placeholders differ  \"{k}\" → \"{v}\"")
    print(f"{len(found)} keys, {len(missing)} missing, {len(unused)} unused", file=sys.stderr)
    return 1 if missing or wrong else 0


if __name__ == "__main__":
    sys.exit(main())
