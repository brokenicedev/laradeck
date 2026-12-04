#!/usr/bin/env python3
"""Wraps the user-visible string literals of Swift files in `tr(...)`.

    scripts/localize.py [--write] FILE...

String interpolations become placeholders: "Run \\(n) tests" -> tr("Run {1} tests", "\\(n)").
Only literals that read as text are converted, never those in contexts that are not shown
(SF Symbols, keys, shortcuts, comparisons, `case "..."` patterns, format strings, paths).
Without --write it prints what it would change. Used once to localize TestDeck; kept for
new files (review the diff: it is a heuristic).
"""
import re
import sys

# Text right before a literal (same line) that means "not shown to the user".
SKIP_CONTEXT = re.compile(
    r"(systemImage:|systemName:|symbol:|keyboardShortcut\(|separator:|format:|AppStorage\(|SceneStorage\("
    r"|forKey:|\bid:|\bkey:|resourceKey:|\.tag\(|\btag:|defaultValue:|appendingPathComponent\(|hasPrefix\("
    r"|hasSuffix\(|contains\(|components\(|replacingOccurrences\(|split\(|URL\(string:|Image\(|NSImage\("
    r"|named:|Color\(hex:|accessibilityIdentifier\(|owner:|runID:|fileURLWithPath:|atPath:|String\(format:"
    r"|\btr\(|trCount\(|one:|other:|Logger|print\(|matchesFilter\(|identifier:|\.sheet\(|filenameExtension:"
    r"|environment\[|\[\"|NSPredicate|path:|executable|arguments|shell\(|run\(\[|\bwhich\(|deckIcon\(|DeckIcon\("
    r"|nameFieldStringValue|Notification\.Name|lastPathComponent|hasPrefix|range\(of:)\s*[^\"]*$"
)
# Whole lines that are never shown: enum raw values, output markers, chart keys, bundle ids…
SKIP_LINE = re.compile(
    r"(^\s*case \"|\bcase \w+ = \"|\benum \w+|markers|\.value\(|chartForegroundStyleScale|\(\"com\.|\(\"dev\.|CommandLine\("
    r"|CommandBox\(|WindowGroup\(|Window\(\"Design|CFBundle|static let \w+(Name|ID) =|\bID = \"|\[\"Cypress\"\]|\[\"Playwright\"\])"
)
# Product names: identical in every language.
NAMES = {"PHPUnit", "Pest", "Cypress", "Playwright", "Vitest", "Jest", "Xdebug", "PCOV", "PHP", "JS", "Node", "PhpStorm",
         "Visual Studio Code", "Cursor", "Zed", "Sublime Text", "Nova", "Xcode", "Terminal", "Warp", "Ghostty", "iTerm",
         "Laravel Sail", "Docker Compose", "TestDeck", "PHPStan", "Pint", "OK"}
IDENTIFIER = re.compile(r"^[a-z][A-Za-z0-9_.\-/:]*$")       # symbol names, keys, file names
ALL_CAPS = re.compile(r"^[A-Z0-9_]+$")
LETTER = re.compile(r"[A-Za-z]")


def parse_literal(src, i):
    """src[i] == '"' (not \"\"\"). Returns (end, segments) with end after the closing quote;
    segments: ('text', raw) / ('interp', expression source)."""
    j = i + 1
    segments, text = [], ""
    while j < len(src):
        c = src[j]
        if c == "\\" and j + 1 < len(src) and src[j + 1] == "(":
            if text:
                segments.append(("text", text))
                text = ""
            k, depth = j + 2, 1
            while k < len(src) and depth:
                if src[k] == '"':
                    k, _ = parse_literal(src, k)
                    continue
                if src[k] == "(":
                    depth += 1
                elif src[k] == ")":
                    depth -= 1
                k += 1
            segments.append(("interp", src[j + 2:k - 1]))
            j = k
            continue
        if c == "\\":
            text += src[j:j + 2]
            j += 2
            continue
        if c == '"':
            if text:
                segments.append(("text", text))
            return j + 1, segments
        if c == "\n":
            return None, None
        text += c
        j += 1
    return None, None


def literals(src):
    """Top-level string literals: (start, end, segments)."""
    i, out = 0, []
    while i < len(src):
        if src.startswith("//", i):
            i = src.find("\n", i)
            i = len(src) if i < 0 else i
            continue
        if src.startswith("/*", i):
            i = src.find("*/", i)
            i = len(src) if i < 0 else i + 2
            continue
        if src.startswith('"""', i):
            end = src.find('"""', i + 3)
            i = len(src) if end < 0 else end + 3
            continue
        if src.startswith('#"', i):
            end = src.find('"#', i + 2)
            i = len(src) if end < 0 else end + 2
            continue
        if src[i] == '"':
            end, segments = parse_literal(src, i)
            if end is None:
                i += 1
                continue
            out.append((i, end, segments))
            i = end
            continue
        i += 1
    return out


def is_text(segments):
    text = "".join(raw for kind, raw in segments if kind == "text")
    if not LETTER.search(re.sub(r"\\.", "", text)) or '\\"' in text:
        return False
    stripped = text.strip()
    if stripped in NAMES and len(segments) == 1:
        return False
    if " " not in stripped and len(segments) > 1 and re.match(r"^[a-z][A-Za-z0-9_.\-/:]*[-.:_/]$", stripped):
        return False  # ids and keys such as "project-\\(id)"
    if " " not in stripped and len(segments) == 1 and (IDENTIFIER.match(stripped) or ALL_CAPS.match(stripped)):
        return False
    if stripped.startswith(("/", "-", "~/", "$", "http", "%", ".", "#", "*.", "{", "<", "&", "_", ",", ":")):
        return False
    # Shell commands and code shown as they are.
    if re.match(r"(composer|cp|php|npm|npx|pnpm|yarn|docker|cypress|echo|pecl|CREATE|import|const|git) ", stripped):
        return False
    return True


def convert(src):
    changes, out, last = [], [], 0
    for start, end, segments in literals(src):
        line_start = src.rfind("\n", 0, start) + 1
        before = src[line_start:start]
        line_end = src.find("\n", end)
        line = src[line_start:line_end if line_end >= 0 else len(src)]
        previous = src[src.rfind("\n", 0, max(line_start - 1, 0)) + 1:line_start]
        compared = before.rstrip().endswith(("==", "!=")) or re.match(r"\s*[!=]=", src[end:])
        continuation = line.lstrip().startswith('"') and SKIP_LINE.search(previous)
        if SKIP_CONTEXT.search(before) or SKIP_LINE.search(line) or compared or continuation or not is_text(segments):
            continue
        if any(kind == "interp" and re.search(r'\? *"" *: *"', raw) for kind, raw in segments):
            print(f"PLURAL {src.count(chr(10), 0, start) + 1}: {src[start:end]}", file=sys.stderr)
            continue
        key, args = "", []
        for kind, raw in segments:
            if kind == "text":
                key += raw
            else:
                args.append(raw)
                key += "{%d}" % len(args)
        call = 'tr("' + key + '"' + "".join(', "\\(' + a + ')"' for a in args) + ")"
        out.append(src[last:start] + call)
        last = end
        changes.append((src.count("\n", 0, start) + 1, src[start:end], call))
    out.append(src[last:])
    return "".join(out), changes


def main(argv):
    write = "--write" in argv
    files = [a for a in argv if a != "--write"]
    total = 0
    for path in files:
        src = open(path, encoding="utf-8").read()
        new, changes = convert(src)
        total += len(changes)
        for line, old, call in changes:
            print(f"{path}:{line}: {old}  ->  {call}")
        if write and changes:
            open(path, "w", encoding="utf-8").write(new)
    print(f"{total} literals", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1:])
