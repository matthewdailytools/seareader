"""Invariants for the full-book Apple reader traversal."""
import unittest
from tempfile import TemporaryDirectory
from pathlib import Path

from apple_page_roundtrip import check_book, source_text
from FormatFeed.multilingual_fixtures import SAMPLES, write_base_fixtures


def spread(first, *leaves, total=3):
    return dict(first=first, last=first + len(leaves) - 1, total=total, leaves=list(leaves))


class ReaderTraversalTests(unittest.TestCase):
    def setUp(self):
        self.start = spread(1, ["甲乙"], ["Harbor", "Watch"])
        self.end = spread(3, ["مصباح المساء."])
        self.original = "甲乙\nHarbor Watch\nمصباح المساء."

    def test_odd_last_leaf_and_intact_return_spread(self):
        check_book([self.start, self.end, self.start], self.original, 3, 2, facing=True)

    def test_txt_requires_pairs_even_when_every_character_round_trips(self):
        for widths in [(2, 2, 1), (2, 2, 2), (1, 2, 2), (2, 1, 2), (2, 1, 1)]:
            with self.subTest(widths=widths):
                total = sum(widths)
                source = "abcdef"[:total]
                forward = []
                index = 0
                for width in widths:
                    leaves = [[letter] for letter in source[index:index + width]]
                    forward.append(spread(index + 1, *leaves, total=total))
                    index += width
                visits = forward + forward[-2::-1]
                args = (visits, source, total, len(visits) - 1)
                if widths in [(2, 2, 1), (2, 2, 2)]:
                    check_book(*args, facing=True, plain_text=True)
                else:
                    with self.assertRaisesRegex(ValueError, "Unpaired TXT page"):
                        check_book(*args, facing=True, plain_text=True)
                if widths == (2, 1, 2):
                    # A three-page EPUB chapter followed by a two-page chapter.
                    check_book(*args, facing=True, plain_text=False)

    def test_complete_single_page_trace_cannot_pass_as_facing(self):
        visits = [spread(i, ["ABCD"[i - 1]], total=4) for i in (1, 2, 3, 4, 3, 2, 1)]
        check_book(visits, "ABCD", 4, 6, facing=False)
        with self.assertRaisesRegex(ValueError, "Incomplete coverage"):
            check_book(visits, "ABCD", 4, 6, facing=True)

    def test_reversed_facing_leaves_fail_even_when_return_matches(self):
        first = spread(1, ["الفصل"], ["الأول"], total=4)
        second = spread(3, ["الفصل"], ["الثاني"], total=4)
        original = "الفصل الأول الفصل الثاني"
        check_book([first, second, first], original, 4, 2, facing=True)
        swapped = spread(1, ["الأول"], ["الفصل"], total=4)
        with self.assertRaisesRegex(ValueError, "Page 1"):
            check_book([swapped, second, swapped], original, 4, 2, facing=True)

    def test_repeated_body_with_correct_numbers_and_return(self):
        a, b, c = [spread(i, [value]) for i, value in enumerate(["abc", "abc", "ghi"], 1)]
        with self.assertRaisesRegex(ValueError, "Page 2"):
            check_book([a, b, c, b, a], "abc def ghi", 3, 4, facing=False)

    def test_returns_do_not_reverse_text_or_leaf_order(self):
        for wrong in [spread(1, ["乙甲"], ["Harbor", "Watch"]), spread(1, ["Harbor", "Watch"], ["甲乙"])]:
            with self.assertRaisesRegex(ValueError, "Return visits"):
                check_book([self.start, self.end, wrong], self.original, 3, 2, facing=True)

    def test_no_skips_or_truncation(self):
        for wrong in [spread(2, ["مصباح المساء."]), spread(3, ["  "]), spread(3, ["مصباح المساء"]),
                      spread(3, ["مصباحالمساء."]), spread(3, ["مصباح المساء."], total=4)]:
            with self.subTest(wrong=wrong), self.assertRaises(ValueError):
                check_book([self.start, wrong, self.start], self.original, 3, 2, facing=True)

    def test_preserves_interior_whitespace(self):
        a = spread(1, ["foo bar"], total=2)
        b = spread(2, ["end"], total=2)
        for original in ["foo\nbar end", "foo  bar end"]:
            with self.assertRaisesRegex(ValueError, "Page 1"):
                check_book([a, b, a], original, 2, 2, facing=False)

    def test_ruby_hints_may_be_separate_but_not_dropped_or_reordered(self):
        def check(fragments):
            a = spread(1, fragments, total=2)
            b = spread(2, ["終"], total=2)
            check_book([a, b, a], "今日は晴はれ\n終", 2, 2, facing=False)
        check(["今日は", "晴は", "れ"])
        check(["今日は", "晴", "は", "れ"])
        for wrong in [["今日は", "晴", "れ"], ["今日は", "は", "晴", "れ"]]:
            with self.assertRaisesRegex(ValueError, "Page 1"):
                check(wrong)

    def test_original_text_matches_in_both_formats(self):
        with TemporaryDirectory() as scratch:
            root = Path(scratch)
            write_base_fixtures(root)
            for sample in SAMPLES:
                txt = source_text(root / f"{sample.name}.txt", sample.encoding)
                path = root / f"{sample.name}.epub"
                epub = source_text(path, sample.encoding, include_ruby=False)
                self.assertEqual(txt.split(), epub.split())
                self.assertTrue(epub.endswith(sample.last))
                if sample.name == "ja-vertical":
                    self.assertEqual(source_text(path, sample.encoding).count("潮汐ちょうせき"), 72)


if __name__ == "__main__":
    unittest.main()
