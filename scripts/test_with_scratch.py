"""Exercise cleanup against synthetic leases inside a private temporary directory."""

import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("scratch", Path(__file__).with_name("with-scratch.py"))
scratch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scratch)

android_spec = importlib.util.spec_from_file_location("android_check", Path(__file__).resolve().parents[1] / "native/android/check.py")
android = importlib.util.module_from_spec(android_spec)
android_spec.loader.exec_module(android)


@unittest.skipUnless(os.name == "nt", "Windows file sharing locks")
class ScratchWindowsCleanupTests(unittest.TestCase):
    def test_cleanup_waits_for_an_exiting_process_to_release_its_artifact(self):
        holder = None
        temporary = scratch.ScratchDirectory()
        root = Path(temporary.name)
        artifact = root / "probe.dll"
        artifact.write_bytes(b"temporary probe")
        program = r"""
import ctypes, ctypes.wintypes as wt, sys, time
kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, wt.LPVOID, wt.DWORD, wt.DWORD, wt.HANDLE]
kernel.CreateFileW.restype = wt.HANDLE
kernel.CloseHandle.argtypes = [wt.HANDLE]
handle = kernel.CreateFileW(sys.argv[1], 0x80000000, 0, None, 3, 0x80, None)
if handle == ctypes.c_void_p(-1).value:
    raise ctypes.WinError(ctypes.get_last_error())
print('locked', flush=True)
time.sleep(0.8)
kernel.CloseHandle(handle)
"""
        try:
            holder = subprocess.Popen([sys.executable, "-B", "-c", program, str(artifact)],
                                      stdout=subprocess.PIPE, text=True)
            self.assertEqual(holder.stdout.readline().strip(), "locked")
            temporary.cleanup()
            self.assertFalse(root.exists())
            self.assertEqual(holder.wait(timeout=5), 0)
        finally:
            if holder is not None:
                if holder.poll() is None:
                    holder.kill()
                holder.wait()
                holder.stdout.close()
            temporary.cleanup()


@unittest.skipUnless(os.name == "posix", "POSIX process groups")
class ScratchProcessTests(unittest.TestCase):
    def test_preview_children_stop_before_removal_and_preserve_exit_status(self):
        server = """
import os, pathlib, signal, sys, time
marker = pathlib.Path(sys.argv[1])
work = pathlib.Path(os.environ['SEAREADER_SCRATCH'])
def stop(*_):
    marker.write_text('stopped' if (work / '.lease').exists() else 'too late')
    sys.exit(0)
signal.signal(signal.SIGTERM, stop)
marker.write_text('ready')
time.sleep(8)
"""
        launcher = """
import os, pathlib, subprocess, sys, time
root = pathlib.Path(sys.argv[1])
markers = [root / str(i) for i in range(2)]
for marker in markers:
    subprocess.Popen([sys.executable, '-B', '-c', sys.argv[2], str(marker)])
deadline = time.monotonic() + 5
while not all(m.exists() and m.read_text() == 'ready' for m in markers):
    if time.monotonic() >= deadline:
        sys.exit(99)
    time.sleep(0.02)
sys.exit(int(sys.argv[3]))
"""
        for status in (0, 7):
            with self.subTest(status=status), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                result = subprocess.run(
                    [sys.executable, "-B", scratch.__file__, "--publish-in", folder,
                     sys.executable, "-B", "-c", launcher, folder, server, str(status)],
                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    env=dict(os.environ, SEAREADER_SCRATCH=folder), timeout=30)
                self.assertEqual(result.returncode, status)
                self.assertEqual(sorted(p.name for p in root.iterdir()), ["0", "1"])
                self.assertEqual([(root / str(i)).read_text() for i in range(2)], ["stopped"] * 2)


class AndroidRetentionTests(unittest.TestCase):
    def test_unpin_does_not_promote_and_republish_does(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            release = root / "release"
            release.mkdir()
            versions = []
            for index in range(4):
                sources = {name: root / name for name in android.CANDIDATE_FILES}
                for name, path in sources.items():
                    path.write_bytes(f"{index}-{name}".encode())
                hashes = {name: android.sha256(path) for name, path in sources.items()}
                android.promote_candidate(release, root, sources, hashes)
                package = release / "-".join(value[:12] for value in hashes.values())
                versions.append((package, hashes))
                past = time.time() - 500 + index
                for item in (package / "SHA256SUMS", package):
                    os.utime(item, (past, past))

            old, rollback, current, pinned = [pair[0] for pair in versions]
            (pinned / ".keep").touch()
            (old / ".keep").touch()
            (old / ".keep").unlink()
            self.assertEqual(android.prune_candidates(release, apply=False, minimum_age=0), 1)
            self.assertTrue(old.exists())
            self.assertEqual(android.prune_candidates(release, minimum_age=0), 1)
            self.assertEqual(set(release.iterdir()), {rollback, current, pinned})
            android.promote_candidate(release, root, sources, versions[1][1])
            (pinned / ".keep").unlink()
            self.assertEqual(android.prune_candidates(release, minimum_age=0), 1)
            self.assertEqual(set(release.iterdir()), {rollback, pinned})


@unittest.skipUnless(os.name == "posix", "POSIX lease recovery")
class ScratchCleanupTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.prefix = "seareader-scratch-test."

    def run_folder(self, suffix):
        folder = self.root / (self.prefix + suffix)
        folder.mkdir()
        return folder

    def test_interrupted_cleanup_can_resume_as_soon_as_the_lease_unlocks(self):
        folder = self.run_folder("12345678")
        outside = self.root / "kept"
        outside.mkdir()
        (outside / "proof").write_text("untouched")
        (folder / "work").mkdir()

        def interrupt(_):
            # A second sweep must leave this run alone while removal is active.
            self.assertEqual((folder / ".lease").read_bytes(), scratch.REMOVING)
            self.assertEqual(scratch.reap_abandoned_runs(self.root, self.prefix), 0)
            raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt), patch.object(scratch, "rmtree", interrupt):
            with scratch.run_lease(folder):
                pass
        (folder / "link").symlink_to(outside, target_is_directory=True)
        self.assertEqual(scratch.reap_abandoned_runs(self.root, self.prefix, apply=False), 1)
        self.assertTrue((folder / "work").is_dir())
        self.assertEqual(scratch.reap_abandoned_runs(self.root, self.prefix), 1)
        self.assertFalse(folder.exists())
        self.assertEqual((outside / "proof").read_text(), "untouched")

    def test_only_exact_cleanup_state_can_bypass_age_check(self):
        unknown = self.run_folder("unknown1")
        fresh = self.run_folder("fresh123")
        partial = self.run_folder("partial1")
        old = self.run_folder("expired1")
        (fresh / ".lease").touch()
        (partial / ".lease").write_bytes(scratch.REMOVING[:-1])
        (old / ".lease").touch()
        past = time.time() - 8 * 86400
        os.utime(old / ".lease", (past, past))
        self.assertEqual(scratch.reap_abandoned_runs(self.root, self.prefix), 1)
        self.assertFalse(old.exists())
        self.assertTrue(all(folder.is_dir() for folder in (unknown, fresh, partial)))


if __name__ == "__main__":
    unittest.main()
