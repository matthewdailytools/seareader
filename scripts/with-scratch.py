#!/usr/bin/env python3
"""Run a command with a temporary directory owned by this invocation."""

import hashlib
import os
import re
import signal
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager, suppress
from pathlib import Path
from shutil import rmtree


REMOVING = b"seareader-scratch-removing-v1\n"


class ScratchDirectory(tempfile.TemporaryDirectory):
    """Allow Windows scanners and exiting processes to release this run's files."""

    def cleanup(self):
        # The Print Replica probe deliberately creates paths beyond MAX_PATH.
        # Keep normal paths in child environments and use extended paths only for cleanup.
        if os.name == "nt":
            path = os.path.abspath(self.name)
            if not path.startswith("\\\\?\\"):
                self.name = "\\\\?\\UNC\\" + path[2:] if path.startswith("\\\\") else "\\\\?\\" + path
        for attempt in range(12):
            try:
                super().cleanup()
                return
            except PermissionError:
                if os.name != "nt" or attempt == 11:
                    raise
                time.sleep(0.2 * (attempt + 1))


def scratch_roots(checkout, temp_root, publish_root):
    """Return the standard locations for disposable runs of this checkout."""
    roots = {temp_root.resolve(), publish_root.resolve()}
    if sys.platform == "darwin":
        cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / "Library/Caches")
        roots.add((cache / "SeaReaderBuild").resolve())
    release = checkout / "release"
    if not release.is_symlink():
        for name in ("android", "device-acceptance", "ios", "macos", "windows-native"):
            output = release / name
            if not output.is_symlink():
                roots.add(output)
    return sorted(roots)


def clear_payload(folder):
    """Keep the locked lease until all potentially expensive removals have finished."""
    for entry in folder.iterdir():
        if entry.name == ".lease":
            continue
        if not entry.is_symlink() and entry.is_dir():
            rmtree(entry)
        else:
            entry.unlink()


@contextmanager
def run_lease(folder):
    with (folder / ".lease").open("xb") as lease:
        if os.name != "posix":
            yield {}
            return
        import fcntl

        fcntl.flock(lease, fcntl.LOCK_EX)
        try:
            yield {"pass_fds": (lease.fileno(),)}
        finally:
            # TemporaryDirectory can unlink .lease first. Empty large trees while
            # the lease is locked, leaving permission retries to TemporaryDirectory.
            with suppress(OSError):
                lease.write(REMOVING)
                lease.flush()
            with suppress(OSError):
                if not folder.is_symlink() and os.path.samestat(os.fstat(lease.fileno()), (folder / ".lease").lstat()):
                    clear_payload(folder)


def reap_abandoned_runs(parent, prefix, *, apply=True, report=False):
    """Reclaim unlocked runs after seven days or finish an interrupted removal."""
    import fcntl

    cutoff = time.time() - 7 * 24 * 60 * 60
    reclaimed = 0
    for folder in parent.glob(prefix + "*"):
        suffix = folder.name[len(prefix):]
        if not re.fullmatch(r"[a-z0-9_]{8}", suffix) or folder.is_symlink():
            continue
        try:
            fd = os.open(folder / ".lease", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            with os.fdopen(fd, "rb") as lease:
                info = os.fstat(lease.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid():
                    continue
                fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
                if info.st_mtime > cutoff and lease.read(len(REMOVING) + 1) != REMOVING:
                    continue
                # A different sweep may have removed this lease while we opened it.
                if not os.path.samestat(info, (folder / ".lease").lstat()):
                    continue
                if apply:
                    clear_payload(folder)
                    (folder / ".lease").unlink()
                    folder.rmdir()
                reclaimed += 1
                if report:
                    print(f"{'Removed' if apply else 'Would remove'} scratch directory: {folder}")
        except (FileNotFoundError, NotADirectoryError, BlockingIOError):
            continue
        except OSError as error:
            print(f"Could not reclaim {folder}: {error}", file=sys.stderr)
    return reclaimed


def stop_owned_group(group, *, interrupted):
    """Drain only the private process group created for a non-interactive run."""
    # A launcher may exit before its preview server. Interrupted runs already
    # received the forwarded signal and can need longer for simulator shutdown.
    if not interrupted:
        try:
            os.killpg(group, signal.SIGTERM)
        except (ProcessLookupError, PermissionError):
            return
    deadline = time.monotonic() + (20 if interrupted else 3)
    while time.monotonic() < deadline:
        try:
            os.killpg(group, 0)
        except (ProcessLookupError, PermissionError):
            return
        time.sleep(0.05)
    try:
        os.killpg(group, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass


def main(command):
    if not command:
        print("Usage: with-scratch.py command [arguments...]", file=sys.stderr)
        return 2

    child = None
    received_signal = None
    own_group = os.name == "posix" and not sys.stdin.isatty()

    def forward(signum, _frame):
        nonlocal received_signal
        received_signal = signum
        if child is None:
            return
        try:
            if own_group:
                os.killpg(child.pid, signum)
            elif child.poll() is None:
                if os.name == "posix":
                    child.send_signal(signum)
                else:
                    child.terminate()
        except ProcessLookupError:
            pass

    signals = (signal.SIGINT, signal.SIGTERM)
    if os.name == "posix":
        signals += (signal.SIGHUP,)
    for signum in signals:
        signal.signal(signum, forward)

    checkout = Path(__file__).resolve().parent.parent
    identifier = hashlib.sha256(os.fsencode(checkout)).hexdigest()[:16]
    prefix = f"seareader-scratch-{identifier}."
    temp_root = Path(tempfile.gettempdir())
    parent = temp_root
    if command[0] == "--cleanup":
        if command[1:] not in ([], ["--apply"]):
            print("Usage: with-scratch.py --cleanup [--apply]", file=sys.stderr)
            return 2
        apply = command[1:] == ["--apply"]
        if os.name == "posix":
            reclaimed = sum(reap_abandoned_runs(location, prefix, apply=apply, report=True)
                            for location in scratch_roots(checkout, temp_root, parent))
            if not reclaimed:
                print("No eligible abandoned scratch directories.")
        else:
            print("Abandoned scratch scanning is available on macOS and Linux.")
        sys.stdout.flush()
        return subprocess.call([sys.executable, "-B", str(checkout / "native/android/check.py"),
                                "--prune-candidates", *(["--apply"] if apply else [])])
    if command[0] == "--publish-in":
        if len(command) < 3:
            print("Usage: with-scratch.py --publish-in directory command [arguments...]",
                  file=sys.stderr)
            return 2
        parent = Path(command[1]).resolve()
        parent.mkdir(parents=True, exist_ok=True)
        command = command[2:]
    if os.name == "posix":
        if os.environ.get("SEAREADER_SCRATCH"):
            reap_abandoned_runs(parent, prefix)
        else:
            for location in scratch_roots(checkout, temp_root, parent):
                reap_abandoned_runs(location, prefix)
    with ScratchDirectory(prefix=prefix, dir=parent) as scratch:
        env = dict(os.environ, SEAREADER_SCRATCH=scratch, TMPDIR=scratch,
                   TEMP=scratch, TMP=scratch, PYTHONDONTWRITEBYTECODE="1")
        with run_lease(Path(scratch)) as options:
            try:
                child = subprocess.Popen(command, env=env, start_new_session=own_group, **options)
            except FileNotFoundError:
                print(f"Command not found: {command[0]}", file=sys.stderr)
                return 127
            if received_signal is not None:
                forward(received_signal, None)
            while received_signal is None or not own_group:
                try:
                    child.wait(timeout=0.25)
                    break
                except subprocess.TimeoutExpired:
                    continue
            if own_group:
                child.poll()
                stop_owned_group(child.pid, interrupted=received_signal is not None)
            status = child.wait()

    if received_signal is not None:
        return 128 + received_signal
    return status if status >= 0 else 128 - status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
