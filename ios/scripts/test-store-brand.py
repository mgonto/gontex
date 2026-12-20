#!/usr/bin/env python3
"""Checks for store-brand.py's renaming and its reading of the mark, and for the listing.

    python3 -I ios/scripts/test-store-brand.py
"""

import importlib.util
import pathlib
import unittest

HERE = pathlib.Path(__file__).resolve().parent


def load(name: str):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


brand = load("store-brand")
listing = load("store-listing")
KEEP = ["Hex for Mac, Windows & Linux", "Hex words file"]


class NamerTests(unittest.TestCase):
    def setUp(self):
        self.namer = brand.Namer("Gontex", KEEP)

    def test_the_name_replaces_hex_as_a_word_only(self):
        self.assertEqual(self.namer("Open Hex, then Hex’s settings"), "Open Gontex, then Gontex’s settings")
        self.assertEqual(self.namer("HexTheme.textBase and hex-dictation"), "HexTheme.textBase and hex-dictation")

    def test_a_phrase_about_hex_keeps_it(self):
        self.assertEqual(self.namer("Hex for Mac, Windows & Linux"), "Hex for Mac, Windows & Linux")
        self.assertEqual(
            self.namer("Hex didn’t open this file: it isn’t a Hex words file."),
            "Gontex didn’t open this file: it isn’t a Hex words file.",
        )

    def test_a_translation_follows_its_source(self):
        # No space before a letter of another script: still the name.
        self.assertEqual(self.namer.translated("Open Hex", "打开Hex", "test"), "打开Gontex")
        # The source keeps every Hex, so the translation does, though the phrase is English.
        self.assertEqual(self.namer.translated("Hex for Mac, Windows & Linux", "Mac、Windows 和 Linux 版 Hex", "test"),
                         "Mac、Windows 和 Linux 版 Hex")
        # One renamed and one kept, in the source's order.
        self.assertEqual(
            self.namer.translated("Hex didn’t open this file: it isn’t a Hex words file.", "Hex 没有打开此文件：它不是 Hex 词汇文件。", "test"),
            "Gontex 没有打开此文件：它不是 Hex 词汇文件。",
        )

    def test_a_key_that_is_not_english_text_is_read_by_its_value(self):
        self.assertEqual(self.namer.translated("settings.title", "Hex settings", "test"), "Gontex settings")


class MarkTests(unittest.TestCase):
    def test_relative_commands_become_absolute_steps(self):
        steps = brand.svg_steps("M10,10 l5,0 v5 h-5 z m20,0 c1,0 2,1 2,2 s1,2 2,2 Z")
        self.assertEqual(steps[0], [("move", 10.0, 10.0), ("line", 15.0, 10.0), ("line", 15.0, 15.0),
                                    ("line", 10.0, 15.0), ("close",)])
        # After a close the pen is back at the subpath's start, and S mirrors the last control.
        self.assertEqual(steps[1], [("move", 30.0, 10.0), ("curve", 31.0, 10.0, 32.0, 11.0, 32.0, 12.0),
                                    ("curve", 32.0, 13.0, 33.0, 14.0, 34.0, 14.0), ("close",)])

    def test_the_mark_fits_the_box_hexs_mark_is_drawn_in(self):
        subpaths = brand.mark_subpaths()
        self.assertEqual(len(subpaths), 2)
        points = [(step[i], step[i + 1]) for steps in subpaths for step in steps for i in range(1, len(step), 2)]
        xs, ys = [p[0] for p in points], [p[1] for p in points]
        self.assertAlmostEqual(max(max(xs) - min(xs), max(ys) - min(ys)), 54, delta=0.1)
        self.assertAlmostEqual((min(xs) + max(xs)) / 2, 32, delta=0.1)
        self.assertAlmostEqual((min(ys) + max(ys)) / 2, 32, delta=0.1)

    def test_the_generated_swift_keeps_the_declarations_callers_use(self):
        view, path = brand.mark_view("Gontex"), brand.mark_path("Gontex")
        for expected in ("struct HexMarkView: View {", "var size: CGFloat = 20", "var color: Color = HexTheme.textBase",
                         "var coreColor: Color? = nil"):
            self.assertIn(expected, view)
        self.assertIn("static func draw(in context: CGContext, rect: CGRect, color: UIColor, coreColor: UIColor?) {", path)
        self.assertEqual(view.count("{"), view.count("}"))
        self.assertEqual(path.count("{"), path.count("}"))


class ListingTests(unittest.TestCase):
    def test_the_listing_fits_apples_limits(self):
        self.assertEqual(listing.problems(listing.fields()), [])

    def test_a_field_over_its_limit_or_a_repeated_keyword_is_a_problem(self):
        found = {"name": "Gontex keyboard", "subtitle": "Two languages", "promo": "", "description": "",
                 "review": "", "keywords": "keyboard,hex,vos,vos"}
        problems = "\n".join(listing.problems(found))
        for expected in ("'keyboard' is already in the name", "'vos' is there twice", "Hex is a keyword"):
            self.assertIn(expected, problems)
        self.assertIn("over Apple's 30", "\n".join(listing.problems(dict(found, name="x" * 31, keywords="a"))))


if __name__ == "__main__":
    unittest.main()
