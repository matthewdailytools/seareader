"""Run with a SeaReader.app path and Accessibility permission. Keep the isolated reader in front."""

import argparse
import json
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time

from reader_window import Reader, launch


def sample(home, probe, label):
    time.sleep(0.65)
    bars = dict(line.split() for line in probe.run("bars"))
    axes = ("AXHorizontalOrientation", "AXVerticalOrientation")
    assert all(axis in bars for axis in axes), f"Missing PDF scrollbars: {bars}"
    offsets = [float(bars[axis]) for axis in axes]
    db = next(home.glob("Library/Application Support/SeaReader*/mac-library.sqlite"))
    with sqlite3.connect(db.as_uri() + "?mode=ro", uri=True) as connection:
        payload, = connection.execute("SELECT payload FROM records WHERE namespace='reading'").fetchone()
    record = json.loads(payload)
    anchor = record["fixedViewport"]
    print(label, offsets, anchor, flush=True)
    assert record["position"]["chapter"] == anchor["page"] == 0
    return offsets, anchor


def compare(before, after):
    bars, anchor = before
    restored_bars, restored = after
    assert anchor["zoom"] == restored["zoom"]
    for old, new in [(bars, restored_bars), (anchor["paper"], restored["paper"]),
                     (anchor["window"], restored["window"])]:
        assert max(abs(a - b) for a, b in zip(old, new)) < 0.025, (old, new)


def run(app, root):
    reader_probe, pdf_probe = root / "reader", root / "pdf"
    for name, binary in [("ReaderProbe", reader_probe), ("PDFProbe", pdf_probe)]:
        source = Path(__file__).with_name(name + ".swift")
        subprocess.run(["xcrun", "swiftc", source, "-o", binary], check=True)
    chart, home = root / "chart.pdf", root / "home"
    subprocess.run([pdf_probe, "chart", chart], check=True)
    with launch(app, chart, reader_probe, home, "单页") as reader:
        probe = Reader(reader.process, pdf_probe)
        probe.run("press", "显示工具", wait=True)
        probe.run("press", "排版", wait=True)
        time.sleep(0.4)
        probe.run("zoom", wait=True)
        time.sleep(0.5)
        probe.run("press", "关闭", wait=True)
        initial = sample(home, probe, "zoom")
        reader.run("key", 124)
        reader.wheel(-48)
        moved = sample(home, probe, "pan")
        assert moved[1]["zoom"] > 2
        for axis in range(2):
            assert abs(initial[0][axis] - moved[0][axis]) > 0.02, "Native scrollbar did not move"
            assert abs(initial[1]["paper"][axis] - moved[1]["paper"][axis]) > 0.005, "Stale saved anchor"
        # PDFKit can recenter the clip before the final layout callback.
        # Repeat the round trip to catch timing-dependent loss of the pan.
        for width in (900, 960, 900):
            reader.resize(width)
            reader.resize(1100)
            compare(moved, sample(home, probe, f"resize-{width}"))
        reader.run("close")
        time.sleep(0.45)
    with launch(app, chart, reader_probe, home, "单页") as reader:
        compare(moved, sample(home, Reader(reader.process, pdf_probe), "restart"))
    print("PASS PDF zoom, two-axis pan, resize and process restart match native scrollbars and SQLite")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    with tempfile.TemporaryDirectory(prefix="seareader-pdf-") as directory:
        run(parser.parse_args().app.resolve(strict=True), Path(directory))
