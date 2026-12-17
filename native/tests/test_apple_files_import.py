"""Regression checks for the system Files batch import acceptance runner."""
from contextlib import redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import verify_apple_multilingual as qa


class FilesImportTests(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.shelf = self.root / "Library/Application Support/SeaReader"
        self.shelf.mkdir(parents=True)
        self.samples = [self.root / "legacy.txt", self.root / "rtl.epub"]
        self.rows = []
        for sample in self.samples:
            sample.write_bytes(sample.name.encode())
            digest = hashlib.sha256(sample.read_bytes()).hexdigest()
            slot = self.shelf / (digest + sample.suffix)
            slot.write_bytes(sample.read_bytes())
            self.rows.append({"id": digest, "filename": slot.name})
        self.index = self.shelf / "library.json"
        self.write_index(self.rows)

    def write_index(self, books):
        self.index.write_text(json.dumps({"books": books}))

    def test_index_uses_content_ids_even_when_stored_names_differ(self):
        self.write_index(self.rows[::-1])
        self.assertEqual(qa.picker_library_snapshot(self.shelf, self.samples), (self.rows[::-1], None))

    def test_duplicate_cannot_replace_missing_row_even_with_both_files_present(self):
        self.write_index([self.rows[1]] * 2)
        with patch.object(qa, "sim", return_value=str(self.root)):
            with self.assertRaisesRegex(RuntimeError, r"missing=\['legacy.txt'\].*duplicates=1"):
                qa.verify_picker_result("device", "QA", self.samples, self.samples)

    def test_missing_and_stale_and_unknown_together_do_not_hide_ui_failure(self):
        self.write_index([self.rows[1], {"id": "private", "filename": "unknown"}])
        slot = self.shelf / self.rows[1]["filename"]
        slot.write_bytes(b"X" * slot.stat().st_size)
        logs = b"fileproviderd[1] -1005\nother[1] -1005\nfileproviderd[1] -1005 secret\n"
        with patch.object(subprocess, "check_output", return_value=logs):
            output = self.fail_ui()
        self.assertIn("missing=['legacy.txt'] unexpected=1 duplicates=0 invalid_originals=['rtl.epub']", output)
        self.assertIn("fileproviderd -1005 lines=2", output)
        for private in ("private", "unknown", "secret", str(self.root), self.rows[1]["id"]):
            self.assertNotIn(private, output)

    def test_rejects_redirected_original_even_if_bytes_match(self):
        slot = self.shelf / self.rows[0]["filename"]
        for filename in (str(self.root / slot.name), "../" + slot.name):
            with self.subTest(filename=filename):
                self.rows[0]["filename"] = filename
                self.write_index(self.rows)
                _, problem = qa.picker_library_snapshot(self.shelf, self.samples)
                self.assertIn("invalid_originals=['legacy.txt']", problem)
        self.rows[0]["filename"] = slot.name
        self.write_index(self.rows)
        slot.unlink()
        slot.symlink_to(self.samples[0])
        _, problem = qa.picker_library_snapshot(self.shelf, self.samples)
        self.assertIn("invalid_originals=['legacy.txt']", problem)

    def test_unavailable_evidence_preserves_original_failure(self):
        self.index.write_text("{")
        with patch.object(subprocess, "check_output", side_effect=subprocess.TimeoutExpired("log", 15)):
            output = self.fail_ui()
        self.assertIn("shelf unavailable (JSONDecodeError)", output)
        self.assertIn("lines=unavailable", output)

    def test_diagnostic_output_error_preserves_original_failure(self):
        closed = io.StringIO()
        closed.close()
        error = RuntimeError("receipt failed")
        with patch.object(subprocess, "check_output", return_value=b""), redirect_stdout(closed):
            with self.assertRaises(RuntimeError) as raised:
                with qa.report_files_failure("device", "QA", lambda: self.shelf, self.samples):
                    raise error
        self.assertIs(raised.exception, error)

    def test_success_skips_diagnostics(self):
        with patch.object(subprocess, "check_output") as logs:
            with qa.report_files_failure("device", "QA", lambda: self.shelf, self.samples):
                pass
            logs.assert_not_called()

    def fail_ui(self):
        error = RuntimeError("receipt failed")
        output = io.StringIO()
        with redirect_stdout(output), self.assertRaises(RuntimeError) as raised:
            with qa.report_files_failure("device", "QA", lambda: self.shelf, self.samples):
                raise error
        self.assertIs(raised.exception, error)
        return output.getvalue()


if __name__ == "__main__":
    unittest.main()
