#!/usr/bin/env python3
"""Static sanity check for lingqiRemote sources.

Runs without the HarmonyOS toolchain. For every ArkTS/TypeScript source it checks:
  * the file decodes as UTF-8 and has no BOM
  * no tab characters (the project indents with spaces)
  * (), [], {} are balanced outside strings, template literals, regex literals and comments
  * no trailing whitespace at end of line

Usage: python tools/check_sources.py [path ...]
Exit code 0 when every file passes, 1 otherwise.
"""
from __future__ import annotations

import pathlib
import sys

# tools/emu holds the stand-in kernel used by the emulator build; it is not part of the product module.
DEFAULT_DIRS = ("entry/src/main/ets", "tests", "tools/emu")
SUFFIXES = (".ets", ".ts", ".mjs")
OPENERS = {"(": ")", "[": "]", "{": "}"}
CLOSERS = {")": "(", "]": "[", "}": "{"}
# A "/" starts a regex literal when the previous significant character cannot end an expression.
REGEX_PRECEDERS = set("([{,;:!&|?+-*/%=<>~^") | {"\n"}


def scan(text: str) -> list[str]:
    problems: list[str] = []
    stack: list[tuple[str, int]] = []
    i = 0
    line = 1
    n = len(text)
    last_significant = "\n"
    while i < n:
        ch = text[i]
        if ch == "\n":
            line += 1
            i += 1
            last_significant = "\n"
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            if end < 0:
                problems.append(f"line {line}: unterminated block comment")
                break
            line += text.count("\n", i, end)
            i = end + 2
            continue
        if ch in "'\"":
            quote = ch
            i += 1
            closed = False
            while i < n:
                c = text[i]
                if c == "\\":
                    i += 2
                    continue
                if c == "\n":
                    line += 1
                if c == quote:
                    i += 1
                    closed = True
                    break
                i += 1
            if not closed:
                problems.append(f"line {line}: unterminated string")
            last_significant = quote
            continue
        if ch == "`":
            i += 1
            depth = 0
            closed = False
            while i < n:
                c = text[i]
                if c == "\\":
                    i += 2
                    continue
                if c == "\n":
                    line += 1
                if depth == 0 and c == "`":
                    i += 1
                    closed = True
                    break
                if depth == 0 and c == "$" and i + 1 < n and text[i + 1] == "{":
                    depth += 1
                    i += 2
                    continue
                if depth > 0 and c == "}":
                    depth -= 1
                i += 1
            if not closed:
                problems.append(f"line {line}: unterminated template literal")
            last_significant = "`"
            continue
        if ch == "/" and last_significant in REGEX_PRECEDERS:
            i += 1
            in_class = False
            closed = False
            while i < n:
                c = text[i]
                if c == "\\":
                    i += 2
                    continue
                if c == "\n":
                    break
                if c == "[":
                    in_class = True
                elif c == "]":
                    in_class = False
                elif c == "/" and not in_class:
                    i += 1
                    closed = True
                    break
                i += 1
            if not closed:
                problems.append(f"line {line}: unterminated regex literal")
            last_significant = "/"
            continue
        if ch in OPENERS:
            stack.append((ch, line))
        elif ch in CLOSERS:
            if not stack:
                problems.append(f"line {line}: unexpected {ch!r}")
            else:
                opener, opened_at = stack.pop()
                if opener != CLOSERS[ch]:
                    problems.append(f"line {line}: {ch!r} does not match {opener!r} opened on line {opened_at}")
        if not ch.isspace():
            last_significant = ch
        i += 1
    for opener, opened_at in stack:
        problems.append(f"line {opened_at}: {opener!r} is never closed")
    return problems


def main(argv: list[str]) -> int:
    base = pathlib.Path(__file__).resolve().parents[1]
    roots = [pathlib.Path(a) for a in argv] or [pathlib.Path(d) for d in DEFAULT_DIRS]
    files: list[pathlib.Path] = []
    for root in roots:
        path = root if root.is_absolute() else base / root
        if path.is_file():
            files.append(path)
        elif path.is_dir():
            files.extend(sorted(p for p in path.rglob("*") if p.is_file() and p.suffix in SUFFIXES))
        else:
            print(f"missing path: {path}")
            return 1
    failures = 0
    for path in files:
        raw = path.read_bytes()
        problems: list[str] = []
        if raw.startswith(b"\xef\xbb\xbf"):
            problems.append("file starts with a UTF-8 BOM")
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError as error:
            print(f"FAIL {path}: not valid UTF-8 ({error})")
            failures += 1
            continue
        if "\t" in text:
            problems.append("contains tab characters")
        for number, content in enumerate(text.splitlines(), start=1):
            if content != content.rstrip():
                problems.append(f"line {number}: trailing whitespace")
        problems.extend(scan(text))
        rel = path.relative_to(base) if path.is_relative_to(base) else path
        if problems:
            failures += 1
            print(f"FAIL {rel}")
            for problem in problems:
                print(f"  - {problem}")
        else:
            print(f"ok   {rel}")
    print(f"{len(files) - failures}/{len(files)} files passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
