#!/usr/bin/env python3
"""Checks `ios/store/listing.md` against App Store Connect's limits, and prints a field.

    scripts/store-listing.py            every field with its length and its limit
    scripts/store-listing.py keywords   that field's text alone, to paste or pipe

A field is a fenced block whose info string is `text <field>`, or `text <field>.<language>`
for a localization. Fails when one is over its limit, when a keyword repeats a word of its
name or subtitle, or when the keywords name Hex (another app's name in the keywords is
against App Review guideline 2.3.7).
"""

import pathlib
import re
import sys

LISTING = pathlib.Path(__file__).resolve().parent.parent / "store/listing.md"
LIMITS = {"name": 30, "subtitle": 30, "promo": 170, "keywords": 100, "description": 4000, "whatsnew": 4000,
          "review": 4000}


def fields() -> dict:
    text = LISTING.read_text(encoding="utf-8")
    found = dict(re.findall(r"(?ms)^```text ([\w.]+)\n(.*?)\n```$", text))
    missing = sorted(set(LIMITS) - set(found))
    if missing:
        sys.exit(f"store-listing: listing.md has no {', '.join(missing)} field")
    return found


def limit(field: str) -> int:
    """A field's limit: a localization's (`keywords.es`) is its field's."""
    return LIMITS[field.split(".")[0]]


def problems(found: dict) -> list:
    unknown = sorted(name for name in found if name.split(".")[0] not in LIMITS)
    if unknown:
        return [f"{name} is not a field this script knows" for name in unknown]
    out = [f"{name} is {len(text)} characters, over Apple's {limit(name)}"
           for name, text in found.items() if len(text) > limit(name)]
    for name in (name for name in found if name.split(".")[0] == "keywords"):
        suffix = name[len("keywords"):]
        keywords = [word.strip().lower() for word in found[name].split(",")]
        titles = found.get("name" + suffix, "") + " " + found.get("subtitle" + suffix, "")
        taken = set(re.findall(r"\w+", titles.lower()))
        out += [f"{name}: {word!r} is already in the name or the subtitle" for word in keywords if word in taken]
        out += [f"{name}: {word!r} is there twice" for word in sorted(set(keywords)) if keywords.count(word) > 1]
        if "hex" in keywords:
            out.append(f"{name}: Hex is a keyword, and another app's name is against guideline 2.3.7")
        if ", " in found[name]:
            out.append(f"{name}: a space after a comma spends a character")
    return out


def main() -> None:
    found = fields()
    if len(sys.argv) == 2 and sys.argv[1] in found:
        print(found[sys.argv[1]])
        return
    if len(sys.argv) != 1:
        sys.exit(f"usage: store-listing.py [{' | '.join(LIMITS)}]")
    wrong = problems(found)
    if not wrong or "not a field" not in wrong[0]:
        for name, text in found.items():
            print(f"{name:16} {len(text):5} / {limit(name)}")
    for line in wrong:
        print(f"store-listing: {line}")
    if wrong:
        sys.exit(1)


if __name__ == "__main__":
    main()
