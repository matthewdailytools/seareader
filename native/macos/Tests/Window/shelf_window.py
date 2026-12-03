"""Exercise the continue shelf or 24-hour expiry in a Release app using a synthetic library."""

import argparse
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import time


def wait_for(predicate, timeout=12):
    end = time.monotonic() + timeout
    while not predicate():
        if time.monotonic() >= end:
            raise AssertionError(f"Window condition timed out at line {predicate.__code__.co_firstlineno}")
        time.sleep(0.08)


def test_continue_shelf(ax):
    titles = ["海岸来信", "岛屿纪事", "沿河而行", "夏日花园"]

    def arranged(stacked):
        points = [tuple(map(int, row.split())) for row in ax("frames")]
        if len(points) != 3:
            return False
        across, along = (1, 0) if stacked else (0, 1)
        return (len({p[along] for p in points}) == 1 and
                all(a[across] < b[across] for a, b in zip(points, points[1:])))

    for width in (1280, 400, 1280):
        ax("show", str(width))
        wait_for(lambda: arranged(width == 400))
        # Allow the native split view to finish collapsing or restoring its sidebar.
        time.sleep(0.6)
        print("Checking resume buttons at width", width, flush=True)
        labels = ax("list")
        assert [v for v in labels if v.startswith("继续阅读 · ")] == [
            "继续阅读 · " + title for title in titles[:3]
        ]
        first, second = ("继续阅读 · " + title for title in titles[:2])
        ax("focus", first)
        wait_for(lambda: ax("focused") == [first])
        time.sleep(0.25)
        ax("key", "125" if width == 400 else "124")
        wait_for(lambda: ax("focused") == [second])
    # AXPress may report success even when SwiftUI discarded the default action.
    # AXPress alone does not move keyboard focus. Start on the card being activated.
    ax("focus", "继续阅读 · " + titles[0])
    wait_for(lambda: ax("focused") == ["继续阅读 · " + titles[0]])
    ax("press", "继续阅读 · " + titles[0])
    wait_for(lambda: ax("reader") == [titles[0]])
    ax("reader", "close")
    wait_for(lambda: not ax("reader"))
    wait_for(lambda: ax("focused") == ["继续阅读 · " + titles[0]])
    print("PASS accessible resume opens the selected reader and restores card focus")
    labels = ax("list")
    all_books = next(v for v in labels if v.startswith("全部续读") and "4" in v)
    ax("press", all_books)
    wait_for(lambda: ax("title") == ["继续阅读"])

    def full_list():
        labels = ax("list")
        return all(any(title in label for label in labels) for title in titles)

    wait_for(full_list)
    print("PASS three distinct resume buttons across, stacked and across again, full list includes fourth book")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("--continue-shelf", action="store_true", help="Test four active books instead of expiry")
    args = parser.parse_args()
    here = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix="seareader-window-") as directory:
        root = Path(directory)
        home = root / "home"
        probe = root / "probe"
        subprocess.run(["xcrun", "swiftc", here / "ShelfProbe.swift", "-o", probe], check=True)
        subprocess.run([sys.executable, here.parent / "visual_fixture.py", args.fixtures, home,
                        *(["--four-reading"] if args.continue_shelf else [])], check=True)
        database = home / "Library/Application Support/SeaReader/mac-library.sqlite"
        deadline = time.time() + 23
        with sqlite3.connect(database) as db:
            rows = db.execute("SELECT key,payload FROM records WHERE namespace='books'").fetchall()
            for key, payload in rows:
                book = json.loads(payload)
                age = 86400 if book["title"] == "岛屿纪事" else 172800
                book["imported"] = deadline - 978307200 - age
                db.execute("UPDATE records SET payload=? WHERE namespace='books' AND key=?",
                           (json.dumps(book).encode(), key))
        db.close()

        for restart in ([False] if args.continue_shelf else [False, True]):
            process = subprocess.Popen(
                [args.app / "Contents/MacOS/SeaReader", "-ApplePersistenceIgnoreState", "YES",
                 "-interfaceLanguage", "zh-Hans", "-librarySort", "最近阅读",
                 "-libraryGrid", "YES", "-resumeOnLaunch", "NO"],
                env=dict(os.environ, CFFIXED_USER_HOME=str(home)),
            )

            def ax(*command):
                if process.poll() is not None:
                    raise RuntimeError("Test app stopped unexpectedly")
                result = subprocess.run([probe, str(process.pid), *command], text=True,
                                        capture_output=True, timeout=20)
                if result.returncode == 3:
                    return []
                result.check_returncode()
                return result.stdout.splitlines()

            def cards():
                return [line for line in ax("list") if "、TXT、" in line]

            def normal_order():
                items = cards()
                return bool(items and items[0].startswith("海岸来信、") and
                            all("今日上架" not in item for item in items))

            try:
                wait_for(lambda: ax("list"))
                ax("show")
                wait_for(lambda: "全部书籍" in ax("list"))
                if args.continue_shelf:
                    test_continue_shelf(ax)
                    continue
                if not restart:
                    wait_for(lambda: cards()[:1] and cards()[0].startswith("今日上架、岛屿纪事"))
                    ax("press", "全部书籍")
                    wait_for(lambda: cards() and cards()[0].startswith("海岸来信、")
                             and any("今日上架、岛屿纪事" in item for item in cards()))
                    ax("press", "TXT")
                    wait_for(normal_order)
                    ax("press", "首页")
                    wait_for(lambda: cards() and cards()[0].startswith("今日上架、岛屿纪事"))
                    print("PASS Home promotion, All Books ordering and format badge scope", flush=True)
                    time.sleep(max(0, deadline - time.time()))
                wait_for(normal_order, timeout=4)
                print("PASS Restart" if restart else
                      f"PASS Open window refreshed by {time.time() - deadline:.2f}s after expiry", flush=True)
            finally:
                if process.poll() is None:
                    ax("quit")
                    process.wait(timeout=10)


if __name__ == "__main__":
    main()
