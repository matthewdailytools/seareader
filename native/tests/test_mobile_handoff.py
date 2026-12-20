"""Reject stale release references even when older evidence is internally consistent."""
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import unittest
from zipfile import ZipFile

import verify_mobile_handoff as qa


class HandoffTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.ipa = self.root / "release/ios/SeaReader-unsigned.ipa"
        self.ipa.parent.mkdir(parents=True)
        self.ipa.write_bytes(b"changed")
        names = [self.ipa.relative_to(self.root).as_posix(), "zip", "apk", "bundle"]
        self.rows = [f"| {key} | `{name}` | `{'0' * 64}` |" for key, name in zip(qa.LABELS, names)]
        self.table = "\n".join([qa.HEADER, "| --- | --- | --- |", *self.rows])
        self.doc = qa.HEADING + "\n\n" + self.table

    def test_history_cannot_replace_a_missing_or_duplicate_row(self):
        history = "\n\n### History\n" + self.table
        for replacement in ("", self.rows[0] + "\n" + self.rows[0]):
            with self.subTest(replacement=replacement), self.assertRaises(ValueError):
                qa.current_table(self.doc.replace(self.rows[0], replacement) + history)

    def test_wrong_current_hash_even_when_history_matches(self):
        history = self.table.replace("0" * 64, qa.digest(self.ipa))
        with self.assertRaisesRegex(ValueError, "SHA256 mismatch"):
            qa.verify(self.root, self.doc + "\n\n### History\n" + history)

    def test_newer_unpinned_publication_invalidates_handoff(self):
        paths = [self.ipa, self.ipa.with_name("SeaReader-iOS-0.1.0-unsigned.app.zip")]
        for path in paths:
            prefix = "Payload/" if path == self.ipa else ""
            with ZipFile(path, "w") as archive:
                for name in ("SeaReader", "PlugIns/SeaReaderShare.appex/SeaReaderShare"):
                    archive.writestr(prefix + "SeaReader.app/" + name, b"test")
        with ZipFile(self.root / "single", "w") as archive:
            archive.writestr("test", b"test")
        blob = (self.root / "single").read_bytes()
        checksum = qa.digest(self.root / "single")
        folder = self.root / "release/android" / "-".join([checksum[:12]] * 2)
        folder.mkdir(parents=True)
        for ext in ("apk", "aab"):
            path = folder / ("SeaReader-Android-unsigned." + ext)
            path.write_bytes(blob)
            paths.append(path)
        manifest = folder / "SHA256SUMS"
        manifest.write_text("".join(f"{checksum}  {path.name}\n" for path in paths[2:]))
        os.utime(manifest, (1, 1))
        newer = folder.parent / "123456789abc-987654321def"
        newer.mkdir()
        (newer / "SHA256SUMS").touch()
        doc = self.doc
        for row, label, path in zip(self.rows, qa.LABELS, paths):
            doc = doc.replace(row, f"| {label} | `{path.relative_to(self.root).as_posix()}` | `{qa.digest(path)}` |")
        with self.assertRaisesRegex(ValueError, "Newer Android publication"):
            qa.verify(self.root, doc)

    def test_missing_or_changed_sample_manifest(self):
        source = self.root / "source.zip"
        qa.write_device_archive(source)
        for replacement in (None, b"[]"):
            target = self.root / "copy.zip"
            with ZipFile(source) as original, ZipFile(target, "w") as copy:
                for name in original.namelist():
                    if name != "manifest.json":
                        copy.writestr(name, original.read(name))
                if replacement is not None:
                    copy.writestr("manifest.json", replacement)
            with self.subTest(replacement=replacement), self.assertRaisesRegex(ValueError, "manifest differ"):
                qa.verify_samples(target, False)
