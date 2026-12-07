"""Exercise vertical spreads, chapter handoff, and mixed reading direction on macOS.

Pass SeaReader.app and the directory containing the selected EPUB fixtures.
Requires Accessibility permission for the terminal. Keep the test window in front.
"""

import argparse
from contextlib import contextmanager
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time


class Reader:
    def __init__(self, process, probe):
        self.process = process
        self.probe = probe

    def run(self, *args, wait=False):
        deadline = time.monotonic() + 25
        while True:
            if self.process.poll() is not None:
                raise RuntimeError("Test app stopped unexpectedly")
            result = subprocess.run([self.probe, str(self.process.pid), *map(str, args)],
                                    text=True, stdout=subprocess.PIPE, timeout=10)
            if result.returncode != 3 or not wait or time.monotonic() >= deadline:
                result.check_returncode()
                return result.stdout.splitlines()
            time.sleep(0.12)

    def resize(self, width):
        self.run("size", width, wait=True)
        time.sleep(0.4)
        self.run("size", width)
        time.sleep(0.6)
        self.width = width

    def read(self, chapter=None):
        deadline = time.monotonic() + 8
        while True:
            width, *lines = self.run("read")
            label = next((s for s in lines if s.startswith("阅读位置")), "")
            markers = [int(s) for s in lines if s.isdigit()]
            if int(width) == self.width and label and (chapter is None or f"章 {chapter} / 3" in label):
                # In scrolling WebKit content, AX text frames can remain relative to the document.
                print(f"{label} {markers}" if self.presentation == "双页" else label, flush=True)
                return label, markers
            if time.monotonic() >= deadline:
                raise AssertionError(f"Expected width {self.width}, chapter {chapter}, got {width}, {lines}")
            time.sleep(0.12)

    def wheel(self, delta=-24, mode="normal"):
        self.run("wheel", delta, mode)
        time.sleep(0.65)


@contextmanager
def launch(app, fixture, probe, home, presentation):
    home.mkdir(exist_ok=True)
    process = subprocess.Popen(
        [app / "Contents/MacOS/SeaReader", "-ApplePersistenceIgnoreState", "YES",
         "-interfaceLanguage", "zh-Hans", "-goalEnabled", "NO", "-resumeOnLaunch", "NO",
         "-readerPresentation", presentation],
        env=dict(os.environ, CFFIXED_USER_HOME=str(home)),
    )
    reader = Reader(process, probe)
    reader.presentation = presentation
    try:
        reader.run("open", fixture, wait=True)
        reader.resize(1100)
        yield reader
    finally:
        if process.poll() is None:
            try:
                reader.run("quit")
                process.wait(timeout=10)
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait()


def spreads(app, fixture, probe, home):
    with launch(app, fixture, probe, home, "双页") as reader:
        label, first = reader.read(1)
        assert "1–2" in label and first and first[0] == 1
        reader.wheel(mode="cancel")
        assert reader.read(1)[1] == first
        reader.wheel(mode="momentum")
        label, second = reader.read(1)
        assert "3–4" in label and second
        reader.wheel(24)
        assert reader.read(1)[1] == first
        reader.wheel()
        assert reader.read(1)[1] == second
        reader.resize(400)
        assert second[0] in reader.read(1)[1]
        reader.resize(1100)
        assert reader.read(1)[1] == second
        reader.run("close")
        time.sleep(0.45)

    with launch(app, fixture, probe, home, "双页") as reader:
        assert reader.read(1)[1] == second
        seen = first + second
        for _ in range(12):
            reader.wheel()
            label, markers = reader.read()
            if "章 2 / 3" in label:
                break
            seen.extend(markers)
        assert seen == list(range(1, 60)), seen
        reader.read(2)
        reader.wheel()
        label, seen = reader.read(3)
        assert "1–2" in label
        for _ in range(12):
            if seen and seen[-1] == 59:
                break
            reader.wheel()
            seen.extend(reader.read(3)[1])
        assert seen == list(range(1, 60)), seen
    print("PASS vertical spreads in both directions, resize, restart, cancellation and momentum")


def continuous(app, fixture, probe, home):
    with launch(app, fixture, probe, home, "连续") as reader:
        reader.read(1)
        # A single long stroke and its momentum must stop at the chapter end.
        reader.wheel(-1200, "momentum")
        last, _ = reader.read(1)
        assert "本章余 0 页" in last, last
        reader.wheel(mode="momentum")
        reader.read(2)
        reader.wheel(mode="cancel")
        reader.read(2)
        reader.wheel(mode="momentum")
        assert "本章页 1 /" in reader.read(3)[0]
        reader.wheel(24)
        reader.read(2)
        reader.wheel(24)
        assert reader.read(1)[0] == last
        reader.wheel()
        reader.read(2)
        reader.run("key", 121)
        reader.read(3)
        reader.run("key", 116)
        reader.read(2)
    print("PASS continuous chapter handoff in both directions, cancellation, momentum and Page Down/Up")


def mixed_direction(app, fixtures, probe, root):
    for name, vertical_first in [("ja-mixed-default", False), ("ja-mixed-vertical-first", True)]:
        fixture = (fixtures / f"{name}.epub").resolve(strict=True)
        with launch(app, fixture, probe, root / name, "单页") as reader:
            def folio(predicate):
                deadline = time.monotonic() + 20
                while True:
                    status = next((line for line in reader.run("read") if line.startswith("阅读位置")), "")
                    page = re.search(r"页 (\d+) / \d+", status)
                    chapter = re.search(r"章 (\d+) / 2", status)
                    if page and chapter:
                        state = (int(chapter[1]), int(page[1]))
                        if predicate(state):
                            return state
                    if time.monotonic() >= deadline:
                        raise AssertionError(f"{name}: unexpected reader position {status}")
                    time.sleep(0.15)

            first = folio(lambda state: state == (1, 1))
            for chapter in (1, 2):
                vertical = vertical_first if chapter == 1 else not vertical_first
                forward, back = (123, 124) if vertical else (124, 123)
                reader.run("key", forward)
                advanced = folio(lambda state: state == (chapter, first[1] + 1))
                reader.run("key", back)
                returned = folio(lambda state: state == first)
                key = "Left" if vertical else "Right"
                print(f"PASS {name}.epub chapter {chapter}: {key} advances, "
                      f"{first[1]}→{advanced[1]}→{returned[1]}", flush=True)
                if chapter == 1:
                    for _ in range(24):
                        previous = first
                        reader.run("key", forward)
                        first = folio(lambda state: state[0] == 2 or state[1] > previous[1])
                        if first[0] == 2:
                            break
                    assert first == (2, 1), first


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("--case", choices=("spreads", "continuous", "both", "mixed-direction"), default="both")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="seareader-reader-") as directory:
        root = Path(directory)
        probe = root / "probe"
        source = Path(__file__).with_name("ReaderProbe.swift")
        subprocess.run(["xcrun", "swiftc", source, "-o", probe], check=True)
        if args.case == "mixed-direction":
            mixed_direction(args.app, args.fixtures, probe, root)
            return
        fixture = (args.fixtures / "mixed-vertical.epub").resolve(strict=True)
        if args.case != "continuous":
            spreads(args.app, fixture, probe, root / "spreads")
        if args.case != "spreads":
            continuous(args.app, fixture, probe, root / "continuous")


if __name__ == "__main__":
    main()
