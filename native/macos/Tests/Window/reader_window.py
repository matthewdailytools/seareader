"""Exercise multilingual reading, vertical spreads, and chapter handoff on macOS.

Pass SeaReader.app and the directory containing the selected book fixtures.
Requires Accessibility permission for the terminal. Keep the test window in front.
"""

import argparse
import hashlib
from html import escape
import json
from contextlib import closing, contextmanager
import os
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import tempfile
import time
from zipfile import ZipFile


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
def launch(app, fixture, probe, home, presentation, *, reopen_title=None):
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
        if reopen_title is not None:
            reader.run("library-all", wait=True)
            reader.run("resume", reopen_title, wait=True)
        else:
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


def multilingual(app, fixtures, probe, root):
    def visible(reader, *, marker=None, changed=None):
        deadline = time.monotonic() + 20
        while True:
            lines = reader.run("markers", wait=True)
            folio = next((line for line in lines if line.startswith("阅读位置") and "/" in line), None)
            if folio and folio != changed and (marker is None or any(marker in line for line in lines)):
                return folio, lines
            if time.monotonic() >= deadline:
                raise AssertionError(f"Missing reader state: folio={folio}, marker={marker!r}, previous={changed!r}")
            time.sleep(0.15)

    samples = json.loads((fixtures / "manifest.json").read_text(encoding="utf-8"))
    imports = root / "imports"
    imports.mkdir()
    for sample in samples:
        for extension in ("txt", "epub"):
            filename = f"{sample['name']}.{extension}"
            fixture = imports / filename
            shutil.copy2(fixtures / filename, fixture)
            expected_digest = hashlib.sha256(fixture.read_bytes()).hexdigest()
            home = root / filename
            with launch(app, fixture, probe, home, "单页") as reader:
                visible(reader, marker=sample["first"])
                reader.run("press", "显示工具", wait=True)
                opening, _ = visible(reader, marker=sample["first"])
                reader.run("press", "下一页", wait=True)
                next_folio, _ = visible(reader, changed=opening)
                reader.run("press", "上一页")
                returned, _ = visible(reader, marker=sample["first"], changed=next_folio)
                assert returned == opening, (filename, opening, returned)
                found = {}
                for _ in range(100):
                    folio, lines = visible(reader)
                    for marker in (sample["second"], sample["last"]):
                        if marker not in found and any(marker in line for line in lines):
                            found[marker] = folio
                    if len(found) == 2:
                        break
                    reader.run("press", "下一页")
                    visible(reader, changed=folio)
                assert len(found) == 2, (filename, found)
                ending = found[sample["last"]]
                reader.run("close")
            library_books = home / "Library/Application Support/SeaReader/Books"
            original, = library_books.iterdir()
            assert hashlib.sha256(original.read_bytes()).hexdigest() == expected_digest, filename
            database = library_books.parent / "mac-library.sqlite"
            with closing(sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)) as library:
                row, = library.execute("SELECT payload FROM records WHERE namespace = 'books'").fetchall()
                title = json.loads(row[0])["title"]
            fixture.unlink()
            with launch(app, None, probe, home, "单页", reopen_title=title) as reader:
                reopened, _ = visible(reader, marker=sample["last"])
                assert reopened == ending, (filename, ending, reopened)
            assert list(library_books.iterdir()) == [original], filename
            assert hashlib.sha256(original.read_bytes()).hexdigest() == expected_digest, filename
            print(f"PASS {filename} opening={opening} next={next_folio} second={found[sample['second']]} "
                  f"ending={ending} reopened={reopened} sha256={expected_digest}", flush=True)


def rtl_paragraphs(app, fixtures, probe, root):
    def check(reader, marker, description):
        rows = reader.run("horizontal-bounds", marker, "LeftControl", wait=True)
        measurements = {name: (float(x), float(width)) for name, x, width in (row.split("\t") for row in rows)}
        rtl_x, rtl_width = measurements[marker]
        ltr_x, _ = measurements["LeftControl"]
        assert rtl_x - ltr_x > rtl_width / 3, measurements
        print(f"PASS {description}, native text x={rtl_x:.1f} vs LTR x={ltr_x:.1f}", flush=True)

    samples = json.loads((fixtures / "manifest.json").read_text(encoding="utf-8"))
    arabic = next(sample for sample in samples if sample["name"] == "ar-rtl")
    marker = f"<p>{escape(arabic['first'])}</p>"
    source = fixtures / "ar-rtl.epub"
    fixture = root / "authored-paragraph-direction.epub"
    with ZipFile(source) as original, ZipFile(fixture, "w") as amended:
        for entry in original.infolist():
            content = original.read(entry)
            if entry.filename == "EPUB/chapter-1.xhtml":
                markup = content.decode("utf-8")
                assert marker in markup
                content = markup.replace(marker, '<p dir="rtl">AuthorLead هنا يبدأ الفصل الهادئ.</p>'
                                         '<p dir="ltr">LeftControl English text.</p>', 1).encode("utf-8")
            amended.writestr(entry, content)

    with launch(app, fixture, probe, root / "rtl-epub", "单页") as reader:
        check(reader, "AuthorLead", "EPUB authored RTL with a Latin opening")

    plain = root / "continued-arabic-paragraph.txt"
    latin = " ".join(f"Latin{index:03}" for index in range(180))
    plain.write_text(f"هذا هو النص العربي المقصود بعد حركة القراءة. {latin}\u2028ContinuedRTL هنا نهاية الفقرة.\n\n"
                     "LeftControl English text.\n", encoding="utf-8")
    with launch(app, plain, probe, root / "rtl-txt", "单页") as reader:
        reader.run("press", "显示工具", wait=True)
        for _ in range(10):
            lines = reader.run("markers", wait=True)
            if any("ContinuedRTL" in line for line in lines) and any("LeftControl" in line for line in lines):
                assert any(line.startswith("Latin") for line in lines), lines
                check(reader, "ContinuedRTL", "TXT RTL across a page boundary with a Latin continuation")
                break
            reader.run("press", "下一页", wait=True)
            time.sleep(0.16)
        else:
            raise AssertionError("The TXT continuation and the independent LTR paragraph were not visible together")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("--case", choices=("spreads", "continuous", "both", "mixed-direction", "multilingual", "rtl-paragraphs"),
                        default="both")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="seareader-reader-") as directory:
        root = Path(directory)
        probe = root / "probe"
        source = Path(__file__).with_name("ReaderProbe.swift")
        subprocess.run(["xcrun", "swiftc", source, "-o", probe], check=True)
        if args.case == "multilingual":
            multilingual(args.app, args.fixtures, probe, root)
            return
        if args.case == "rtl-paragraphs":
            rtl_paragraphs(args.app, args.fixtures, probe, root)
            return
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
