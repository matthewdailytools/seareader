"""Keep the shared TXT's source range, geometry and progress in one UI frame."""
import unittest

from verify_android_multilingual import APP, Big5Leaf, big5_snapshot


class Big5SnapshotTests(unittest.TestCase):
    first = "第一章 晨霧\n\n繁體中文舊編碼起點。"
    last = "今天的風向。 [2-36]\n\n繁體中文舊編碼終點。"
    source = first + "\n\n第二章 歸帆\n\n" + last

    def snapshot(self, label="15 / 15", body=None, *, package=APP, bounds="[26,254][1054,2200]",
                 ending=True, duplicate=False):
        control = {"package": APP, "text": label + "\n第二章 歸帆"}
        nodes = [
            {"package": APP, "text": "Back"},
            {"package": package, "text": self.last if body is None else body, "bounds": bounds},
            control,
        ]
        if duplicate:
            nodes.append(control.copy())
        return big5_snapshot(nodes, self.source, ending=ending)

    def test_single_and_facing(self):
        for label in ("15 / 15", "13–14 / 14", "13-14 / 14"):
            with self.subTest(label=label):
                control, leaf = self.snapshot(label)
                self.assertEqual(control["text"].splitlines()[0], label)
                self.assertEqual(leaf, Big5Leaf(label, (26, 254, 1054, 2200),
                                               len(self.source) - len(self.last), len(self.source)))

    def test_opening_requires_first_page_and_exact_prefix(self):
        self.assertEqual(self.snapshot("1–2 / 14", self.first, ending=False)[1].start, 0)
        self.assertIsNone(self.snapshot("2 / 14", self.first, ending=False))
        self.assertIsNone(self.snapshot("1 / 14", "X" + self.first, ending=False))

    def test_rejects_stale_or_ambiguous_progress(self):
        for label in ("14 / 15", "13–14 / 15", "13–15 / 15", "16–15 / 15", "0 / 0", "15 / 15?"):
            with self.subTest(label=label):
                self.assertIsNone(self.snapshot(label))
        self.assertIsNone(self.snapshot(duplicate=True))

    def test_rejects_non_reader_or_altered_content(self):
        self.assertIsNone(self.snapshot(package="other"))
        self.assertIsNone(self.snapshot(bounds="[26,254][1054,254]"))
        self.assertIsNone(self.snapshot(body=self.last.replace("\n\n", "\n")))
        self.assertIsNone(self.snapshot(body=self.last.splitlines()[-1]))
        self.assertIsNone(self.snapshot(body=self.last[:-1]))

    def test_matching_page_number_alone_does_not_restore_the_leaf(self):
        baseline = self.snapshot()[1]
        self.assertNotEqual(baseline, self.snapshot(body=self.last[1:])[1])
        self.assertNotEqual(baseline, self.snapshot(bounds="[26,254][1054,2263]")[1])
