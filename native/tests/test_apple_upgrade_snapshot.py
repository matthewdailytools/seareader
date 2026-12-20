"""Verify that re-reading a migrated book cannot silently modify other books."""
from copy import deepcopy
import unittest

from verify_apple_multilingual import check_upgrade_snapshot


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
