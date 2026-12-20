"""Verify that re-reading a migrated book cannot silently modify other books."""
from copy import deepcopy
from pathlib import Path
import tempfile
import unittest

from verify_apple_multilingual import check_txt_title_reflow, check_upgrade_snapshot


class UpgradeSnapshotTests(unittest.TestCase):
    def setUp(self):
        self.before = {
            key: ({"chapter": 1, "offset": 42}, [{"id": key, "note": "港口"}])
            for key in ("vertical", "other")
        }
        self.after = deepcopy(self.before)

    def test_identical_library(self):
        check_upgrade_snapshot(self.before, self.after, "vertical")

    def test_same_folio_does_not_allow_offset_drift(self):
        self.after["vertical"][0]["offset"] += 1
        with self.assertRaisesRegex(RuntimeError, "position"):
            check_upgrade_snapshot(self.before, self.after, "vertical")
        check_upgrade_snapshot(self.before, self.after, "vertical", repaginated=True)

    def test_reflow_does_not_allow_other_book_to_move(self):
        self.after["other"][0]["offset"] += 1
        with self.assertRaisesRegex(RuntimeError, "position"):
            check_upgrade_snapshot(self.before, self.after, "vertical", repaginated=True)

    def test_reflow_cannot_erase_anchor(self):
        self.after["vertical"] = (None, self.before["vertical"][1])
        with self.assertRaisesRegex(RuntimeError, "position"):
            check_upgrade_snapshot(self.before, self.after, "vertical", repaginated=True)

    def test_reflow_cannot_change_note_or_remove_bookmark(self):
        self.after["vertical"][1][0]["note"] = "changed"
        with self.assertRaisesRegex(RuntimeError, "bookmarks"):
            check_upgrade_snapshot(self.before, self.after, "vertical", repaginated=True)
        self.after["vertical"][1].clear()
        with self.assertRaisesRegex(RuntimeError, "bookmarks"):
            check_upgrade_snapshot(self.before, self.after, "vertical", repaginated=True)

    def test_same_count_different_book(self):
        self.after["replacement"] = self.after.pop("other")
        with self.assertRaisesRegex(RuntimeError, "book set"):
            check_upgrade_snapshot(self.before, self.after, "vertical")


class TitleReflowTests(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.source = Path(root.name) / "en.txt"
        self.text = "🐋[2-33]\nHarbor [2-34]\nEnd."
        self.source.write_text(self.text, encoding="utf-8")
        self.before = "第 38 页，共 38 页，Harbor"
        self.after = "第 37 页，共 37 页，Harbor"

    def check(self, old=16, new=9, chapter=0):
        check_txt_title_reflow(self.source, "Harbor", self.before, self.after,
                               {"chapter": 0, "offset": old}, {"chapter": chapter, "offset": new})

    def test_same_or_earlier_last_page_start(self):
        self.check()
        self.check(new=16)

    def test_wrong_folio_or_chapter(self):
        for invalid in ("第 38 页，共 38 页，Harbor", "第 36 页，共 37 页，Harbor",
                        "第 37 页，共 37 页，Harbor II", "第 37 页，共 37 页，原书 37，Harbor"):
            with self.subTest(invalid=invalid), self.assertRaises(RuntimeError):
                self.after = invalid
                self.check()

    def test_offset_must_contain_old_anchor_in_last_part_of_text(self):
        for args in (dict(new=7), dict(old=1000), dict(new=17), dict(chapter=1)):
            with self.subTest(args=args), self.assertRaises(RuntimeError):
                self.check(**args)
