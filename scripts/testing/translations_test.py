#!/usr/bin/env python3
"""Rovnaký kľúč dvakrát v slovníku prekladov zhodí appku pri prvom texte v danom jazyku (Swift to zistí až za behu)."""
import collections, pathlib, re, sys

path = pathlib.Path(__file__).resolve().parents[2] / "Sources/RsyncCommander/Translations.swift"
language, seen, bad = None, collections.Counter(), []
for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
    start = re.match(r"\s*static let (\w\w): \[String: String\] = \[", line)
    if start:
        language = start[1]
    elif language and line.strip() == "]":
        language = None
    elif language:
        key = re.match(r'\s*("(?:[^"\\]|\\.)*")\s*:', line)
        if key:
            seen[language, key[1]] += 1
            if seen[language, key[1]] == 2:
                bad.append(f"{language}, riadok {number}: {key[1]}")
if not seen:
    sys.exit("FAIL  v Translations.swift sa nenašli žiadne preklady")
for item in bad:
    print("FAIL  preklad dvakrát –", item)
print("preklady bez duplikátov" if not bad else f"duplikátov: {len(bad)}")
sys.exit(1 if bad else 0)
