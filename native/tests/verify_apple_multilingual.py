"""Run the multilingual Release UI matrix on disposable iPhone and iPad simulators."""

import argparse
from datetime import datetime
from contextlib import contextmanager, suppress
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
from threading import Thread
import time
import uuid
from xml.etree import ElementTree
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.matthewdailytools.seareader"
SCHEME = "SeaReaderMultilingualQA"
FIXTURE_BUNDLE_ID = "com.matthewdailytools.seareader.qa-fixtures"
FIXED_GEOMETRY_MODES = {"fixed-epub-geometry-note", "fixed-epub-geometry-roundtrip"}
# UTF-16 position of "English closing marker." in the Apple rendering of epub-exchange/en.epub.
HARBOR_CLOSING_ANCHOR = (1, 4124)

DEVICES = {
    "iphone": ("iPhone 16 Pro", "iPhone-16-Pro"),
    "iphone-se": ("iPhone SE (3rd generation)", "iPhone-SE-3rd-generation"),
    "ipad": ("iPad Pro 11-inch (M4)", "iPad-Pro-11-inch-M4-8GB"),
}


def sim(*arguments):
    return subprocess.check_output(["xcrun", "simctl", *arguments], text=True).strip()


def simulator_clipboard(device, previous):
    # UIKit may return from a menu action before the simulator publishes its
    # replacement pasteboard item. Preserve its bytes, including whitespace.
    deadline = time.monotonic() + 15
    while (remaining := deadline - time.monotonic()) > 0:
        value = subprocess.check_output(["xcrun", "simctl", "pbpaste", device], timeout=remaining)
        if value and value != previous:
            return value
        time.sleep(0.15)
    raise RuntimeError("Simulator clipboard did not publish new text within 15 seconds")


def recorded_run(command, log, *, cwd=None, label=None, appearance_device=None, shelf_exchange=None,
                 on_first_file_choice=None):
    last_selection = None
    with log.open("w", buffering=1) as output:
        process = subprocess.Popen(command, cwd=cwd, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True)
        try:
            with process.stdout as lines:
                for line in lines:
                    output.write(line)
                    if on_first_file_choice and line.startswith("APPLE_MULTILINGUAL_FILES_CHOICE "):
                        on_first_file_choice()
                        on_first_file_choice = None
                    if appearance_device and (request := re.fullmatch(r"APPLE_MULTILINGUAL_REQUEST_APPEARANCE (light|dark)\s*", line)):
                        style = request[1]
                        sim("ui", appearance_device, "appearance", style)
                        if sim("ui", appearance_device, "appearance") != style:
                            raise RuntimeError(f"{label} did not switch the system appearance to {style}")
                    if shelf_exchange and (request := re.fullmatch(
                        r"APPLE_MULTILINGUAL_REQUEST_SHELF "
                        r"(zh-Hans|en|ja|files|page-note-[TE]|selection-txt|selection-epub|selection-direct-(?:txt|epub|vertical|authored-vertical|big5|arabic|chinese|korean)"
                        r"|selection-copy-(?:txt|epub|vertical|pdf|fixed-xhtml)|selection-note-(?:pdf|fixed-epub))\s*", line
                    )):
                        device, directory = shelf_exchange
                        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
                        response = directory / f"{request[1]}.txt"
                        pending = response.with_suffix(".tmp")
                        pending.write_text(str(shelf))
                        pending.replace(response)
                    if shelf_exchange and (request := re.fullmatch(
                        r"APPLE_MULTILINGUAL_REQUEST_CLIPBOARD "
                        r"((?:txt|epub|vertical|pdf|fixed-xhtml|fixed-svg)-(?:plain|source|excerpt)"
                        r"|footnote-(?:horizontal|vertical|fixed)-plain)\s*", line
                    )):
                        device, directory = shelf_exchange
                        # Each plain / sourced / saved selection uses distinct text.
                        selection = not request[1].startswith("footnote-")
                        value = simulator_clipboard(device, last_selection if selection else None)
                        if selection:
                            last_selection = value
                        response = directory / f"{request[1]}.txt"
                        pending = response.with_suffix(".tmp")
                        pending.write_bytes(value)
                        pending.replace(response)
                    if label and line.startswith(("APPLE_MULTILINGUAL_", "APPLE_READING_DATA_")):
                        print(f"{label} {line.rstrip()}", flush=True)
            return_code = process.wait()
        except BaseException:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
            raise
    if return_code != 0:
        lines = log.read_text().splitlines()
        summary = [line for line in lines[:-100] if re.search(r"\berror: |\bXCTAssert\w* failed|\*\* .* FAILED \*\*", line)]
        raise RuntimeError("\n".join([*lines[-100:], *summary[-20:]]))


def prepare_project(work, *, direction_variants=False):
    ios = work / "native/ios"
    ios.mkdir(parents=True)
    for directory in ("Sources", "Shared", "ShareExtension", "Tests", "UITests"):
        shutil.copytree(ROOT / "native/ios" / directory, ios / directory)
    shutil.copy2(ROOT / "native/ios/project.yml", ios)
    for directory in ("macos", "SeaReader.Native"):
        (ios.parent / directory).symlink_to(ROOT / "native" / directory, target_is_directory=True)

    samples = work / "samples"
    command = [sys.executable, "-B", str(ROOT / "native/tests/FormatFeed/multilingual_fixtures.py"), str(samples)]
    if direction_variants:
        command.extend(["--direction-variants", "--mixed-default-direction", "--mixed-vertical-first"])
    subprocess.run(command, check=True)
    generated = ios / "UITests/Generated"
    generated.mkdir(exist_ok=True)
    shutil.copy2(samples / "manifest.json", generated)
    return ios, samples


def prepare_previous_project(work, ios, revision):
    """Stage the previous app sources with the same UI tests as the replacement."""
    ref = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}"],
                                  cwd=ROOT, text=True).strip()
    previous_root = work / "previous"
    previous_root.mkdir()
    archive = work / "previous.tar"
    subprocess.run(["git", "archive", "--output", str(archive), ref, "native/ios",
                    "native/macos/Sources", "native/SeaReader.Native/Assets/LibraryCovers.png"], cwd=ROOT, check=True)
    subprocess.run(["tar", "-xf", str(archive), "-C", str(previous_root)], check=True)
    archive.unlink()
    previous_ios = previous_root / "native/ios"
    shutil.rmtree(previous_ios / "UITests")
    shutil.copytree(ios / "UITests", previous_ios / "UITests")
    print(f"Previous iOS source {ref}", flush=True)
    return previous_ios


def installed_executable_hash(device, app):
    installed = Path(sim("get_app_container", device, BUNDLE_ID, "app"))
    digest = hashlib.sha256((installed / "SeaReader").read_bytes()).hexdigest()
    if digest != hashlib.sha256((app / "SeaReader").read_bytes()).hexdigest():
        raise RuntimeError(f"{device} installed a different executable from the candidate")
    return digest


def open_sample(device, shelf, source):
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    command = ["xcrun", "simctl", "openurl", device, source.as_uri()]

    def imported_sample():
        try:
            index = json.loads((shelf / "library.json").read_text())
            row = next(book for book in index["books"] if book["id"] == digest and book.get("opened"))
            imported = (shelf / row["filename"]).read_bytes()
        except (FileNotFoundError, StopIteration):
            return False
        if hashlib.sha256(imported).hexdigest() != digest:
            raise RuntimeError(f"Imported bytes differ for {source.name}")
        return True

    for attempt in range(1, 4):
        if imported_sample():
            return
        delivered = False
        with subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True) as client:
            deadline = time.monotonic() + 90
            try:
                while (remaining := deadline - time.monotonic()) > 0:
                    try:
                        _, error = client.communicate(timeout=min(1, remaining))
                    except subprocess.TimeoutExpired:
                        # CoreSimulator can stall waiting for its reply after the app imports the book.
                        if imported_sample():
                            return
                        continue
                    delivered = client.returncode == 0
                    if not delivered and not all(
                        token in error for token in ("NSPOSIXErrorDomain", "code=57", "Socket is not connected")
                    ):
                        raise RuntimeError(f"Simulator {device} rejected {source.name}: {error.strip()}")
                    break
            finally:
                if client.poll() is None:
                    client.terminate()
                    try:
                        client.communicate(timeout=2)
                    except subprocess.TimeoutExpired:
                        client.kill()
                        client.communicate()

        deadline = time.monotonic() + (30 if delivered else 10)
        while time.monotonic() < deadline:
            if imported_sample():
                return
            time.sleep(0.25)
        if delivered:
            break
        if attempt < 3:
            print(f"Simulator {device} file handoff interrupted for {source.name}; retrying", flush=True)
    raise RuntimeError(f"Could not open {source.name} using simulator {device}'s file URL handler")


def import_samples(device, app, samples):
    sim("install", device, str(app))
    shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    sim("launch", device, BUNDLE_ID, "-AppleLanguages", "(zh-Hans)", "-resumeOnLaunch", "NO")
    for source in samples:
        open_sample(device, shelf, source)
    sim("terminate", device, BUNDLE_ID)


def prepare_shelf_fixtures(device, label, app, samples, *, selection_notes=False, home_resume=False,
                           saved_excerpts=False):
    # Keep tests of the loaded library independent of the simulator's file-delivery service.
    sim("install", device, str(app))
    shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    shelf.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(samples[0].with_name("manifest.json").read_text())
    metadata = {sample["name"]: sample for sample in manifest}
    books = []
    for source in samples:
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        destination = shelf / (digest + source.suffix)
        shutil.copyfile(source, destination)
        if hashlib.sha256(destination.read_bytes()).hexdigest() != digest:
            raise RuntimeError(f"Prepared fixture bytes differ for {source.name}")
        details = metadata.get(source.stem, {})
        if source.suffix == ".epub" and not details:
            # Generated Find books use their own titles, outside the six-language manifest.
            with ZipFile(source) as archive:
                package = ElementTree.fromstring(archive.read("EPUB/package.opf"))
            dc = "{http://purl.org/dc/elements/1.1/}"
            details = {"title": package.findtext(f".//{dc}title"), "author": package.findtext(f".//{dc}creator", "")}
            if not details["title"]:
                raise RuntimeError(f"No book title in generated EPUB fixture {source.name}")
        book = {"id": digest, "filename": destination.name,
                "title": details["title"] if source.suffix == ".epub" else source.stem,
                "author": details.get("author", ""), "format": source.suffix[1:].upper(), "imported": 0, "favorite": False}
        if home_resume:
            book.update(opened=100 - len(books))
            if book["format"] == "PDF":
                book.update(location=1, readingPageCount=2)
            elif source.stem == "en":
                book.update(title="Harbor Reading Log", author="SeaReader QA")
                if book["format"] == "TXT":
                    book.update(location=1, readingPageCount=9,
                                sourcePosition=dict(chapter=0, offset=source.read_text().index("[1-09]")))
                else:
                    book.update(location=3, sourcePosition=dict(chapter=1, offset=0))
            else:
                # A synced position that hasn't been paginated on this device.
                book.update(sourcePosition=dict(chapter=0, offset=12))
        if selection_notes:
            book["highlights"] = [{"id": str(uuid.uuid4()), "chapter": 0, "offset": 0, "quote": "Chapter",
                                   "note": f"Original {book['format']} note"}]
        if saved_excerpts:
            # Keep the saved records clear of the live selection exercised in the same test.
            record = str(uuid.uuid4())
            if source.suffix == ".txt":
                book["marks"] = [dict(id=record, chapter=0, offset=0, note="Watch the light.", noteOnly=True)]
            elif source.suffix == ".pdf":
                book["pdfHighlights"] = [dict(id=record, page=0, quote="Starting signal on the shore.",
                                              regions=[dict(x=54, y=665, width=163, height=16)], note="Harbor log")]
            elif source.stem == "ja-vertical":
                book["highlights"] = [dict(id=record, chapter=1, offset=0, quote="第二章 夜の灯",
                                           note="灯台の光", noteOnly=True)]
            elif source.stem == "fixed-selection-xhtml":
                book["fixedEPUBHighlights"] = [dict(
                    id=record, page=1, quote="HarborArchive", note="From the desktop",
                    regions=[dict(x=0.07, y=0.29, width=0.42, height=0.05)],
                    windowsPosition='{"page":2,"rects":[[0.07,0.29,0.42,0.05]]}')]
            else:
                book["highlights"] = [dict(id=record, chapter=1, offset=0, quote="Chapter 2: The Lantern")]
        books.append(book)
    with (shelf / "library.json").open("x", encoding="utf-8") as index:
        json.dump({"books": books, "collections": []}, index, ensure_ascii=False)
    print(f"{label} prepared {len(samples)} shelf fixtures with matching SHA-256", flush=True)


def home_resume_fixtures(fixtures):
    from FormatFeed.fixtures import pdf_book

    samples = []
    for number in range(1, 5):
        title = f"Resume Volume {number}"
        sample = fixtures / f"{title}.pdf"
        sample.write_bytes(pdf_book(title, [(f"{title} opening", ()), (f"{title} ending", ())]))
        samples.append(sample)
    return samples + [fixtures / name for name in ("en.txt", "en.epub", "ko.txt")]


def vertical_finish_fixtures(fixtures):
    from dataclasses import replace
    from FormatFeed.fixtures import archive
    from FormatFeed.multilingual_fixtures import SAMPLES, epub_entries, xhtml

    japanese = next(item for item in SAMPLES if item.name == "ja-vertical")
    samples = []
    for columns in ("rl", "lr"):
        # Deliberately oppose the spine direction. The last visible column
        # follows writing-mode, independent of the page-turn preference.
        sample = replace(japanese, name=f"vertical-finish-{columns}", title=f"Last Column {columns.upper()}",
                         epub_writing=f"vertical-{columns}", page_progression="ltr" if columns == "rl" else "rtl")
        entries = epub_entries(sample)
        if columns == "lr":
            entries["EPUB/package.opf"] = entries["EPUB/package.opf"].replace(
                "</metadata>", '<meta property="rendition:flow">scrolled-continuous</meta></metadata>')
        for index, heading in enumerate(sample.headings, 1):
            # Each chapter fits one 1400-unit source block. Only one fits on a screen.
            long = (index == 1) == (columns == "rl")
            # Separate links give WebKit distinct accessibility frames for these
            # columns. One static text node can otherwise span many screens.
            opening = sample.first if index == 1 else sample.second
            body = f'<p id="opening"><a href="chapter-{3 - index}.xhtml#opening">{opening}</a></p>'
            if long:
                body += "".join(f"<p>灯台の記録第{n:02d}行。</p>" for n in range(1, 65))
            if index == 2:
                body += f'<p><a href="chapter-1.xhtml#opening">{sample.last}</a></p>'
            page = xhtml(heading, body, sample)
            if index == 1 and columns == "lr":
                # A short, nonfinal run must retain Next Chapter.
                page = page.replace("<body>", '<body style="writing-mode:vertical-rl">')
            entries[f"EPUB/chapter-{index}.xhtml"] = page
        result = fixtures / (sample.name + ".epub")
        result.write_bytes(archive(list(entries.items()), first_stored=True))
        samples.append(result)
    return samples


def vertical_find_fixtures(fixtures):
    return [fixtures / f"ja-vertical-{direction}-ltr.epub" for direction in ("lr", "rl")]


def directory_scroll_fixture(samples):
    source = samples / "directory-viewport.txt"
    source.write_text("\n\n".join(
        f"Chapter {chapter}: Harbor reference {chapter}\n\nUnique harbor marker {chapter}. "
        + "The harbor chart marks the safe approach at daybreak. " * 8
        for chapter in range(1, 53)
    ), encoding="utf-8")
    return source


def reader_find_fixture(samples):
    source = samples / "find-continuity.txt"
    source.write_text("Starting harbor passage.\n\n" + "\n\n".join(
        f"Q{number:03} marks harbor passage {number:03}. "
        + "The harbor chart marks the safe approach at daybreak. " * 3
        for number in range(1, 521)
    ), encoding="utf-8")
    return source


def pdf_find_step_fixture(samples):
    from FormatFeed.fixtures import pdf_book

    # The batch boundary is on page 1. Its two hits lie on opposite sides of
    # the monochrome page so the UI test can identify the rendered selection.
    source = samples / "pdf-find-step.pdf"
    source.write_bytes(pdf_book("PDF Find Step Ledger", [
        ("Opening log", (" ".join(["Bay"] * 248),
                         "Beacon 249 Bay west of the tower.",
                         "Left 250 Bay by the jetty.",
                         "The ship crossed the quiet arch at the old east port. Right 251 Bay.")),
        ("Final log", ("",) * 20 + ("Distant lights stand near. Final 252 Bay.",)),
    ], include_footer=False))
    return source


def authored_vertical_note_fixture(samples):
    from dataclasses import replace
    from FormatFeed.fixtures import archive
    from FormatFeed.multilingual_fixtures import SAMPLES, epub_entries

    sample = next(sample for sample in SAMPLES if sample.name == "ja-vertical")
    entries = epub_entries(replace(sample, title="Vertical Authored Scroll Note QA"))
    entries["EPUB/package.opf"] = entries["EPUB/package.opf"].replace(
        "</metadata>", '<meta property="rendition:flow">scrolled-continuous</meta></metadata>', 1)
    entries["EPUB/chapter-1.xhtml"] = entries["EPUB/chapter-1.xhtml"].replace(
        "</h1>", '</h1><p>読書注記冒頭 <a href="chapter-2.xhtml#destination">原書リンク</a> 読み続き</p>', 1)
    entries["EPUB/chapter-2.xhtml"] = entries["EPUB/chapter-2.xhtml"].replace(
        "</h1>", '</h1><p id="destination"><a href="chapter-1.xhtml#opening">第二章の着地点</a></p>', 1)
    source = samples / "authored-vertical-note.epub"
    source.write_bytes(archive(list(entries.items()), first_stored=True))
    return source


def selection_find_fixtures(samples):
    from dataclasses import replace
    from FormatFeed.fixtures import archive, pdf_book
    from FormatFeed.multilingual_fixtures import SAMPLES, epub_entries, xhtml

    directory = samples / "selection-find"
    directory.mkdir()
    text = directory / "find-selection-number.txt"
    text.write_text("2\n\nStarting harbor signal.\n\n"
                    + ("A light marks the shallow channel at daybreak.\n\n" * 70)
                    + "Bell 2 at the final dock.\n", encoding="utf-8")
    horizontal = directory / "en.epub"
    with ZipFile(samples / "en.epub") as original:
        entries = {name: original.read(name) for name in original.namelist()}
    chapter = "EPUB/chapter-2.xhtml"
    entries[chapter] = entries[chapter].replace(
        b"</body>", b'<section role="doc-glossary"><dl><dt>Chapter</dt>'
        b'<dd>An authored division of the book.</dd></dl></section></body>')
    horizontal.write_bytes(archive(list(entries.items()), first_stored=True))
    vertical = directory / "find-selection-vertical.epub"
    sample = replace(next(sample for sample in SAMPLES if sample.name == "ja-vertical"),
                     name=vertical.stem, title="Selection Find Vertical")
    entries = epub_entries(sample)
    shared = '<h1 id="opening">港の灯台</h1><p>海の向こうで灯台が光った。</p>'
    for chapter, marker in enumerate(("明け方出航。", "夕暮れ到着。"), 1):
        entries[f"EPUB/chapter-{chapter}.xhtml"] = xhtml(
            sample.headings[chapter - 1], shared + f"<p>{marker}</p>", sample)
    chapter = "EPUB/chapter-2.xhtml"
    entries[chapter] = entries[chapter].replace(
        "</body>", '<section role="doc-glossary"><dl><dt>港の灯台 海の向こうで灯台が光った。</dt>'
        '<dd>A definition for the vertical passage.</dd></dl></section></body>')
    vertical.write_bytes(archive(list(entries.items()), first_stored=True))
    pdf = directory / "find-selection-fixed.pdf"
    # Keep a single selectable word so PDFKit exposes its exact bounds on either screen size.
    pdf.write_bytes(pdf_book("Selection Find Fixed", [("Lighthouse", ()), ("Lighthouse", ())],
                             include_footer=False))
    manifest = json.loads((samples / "manifest.json").read_text())
    manifest.append({"name": sample.name, "title": sample.title})
    (directory / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False), encoding="utf-8")
    return [text, horizontal, vertical, pdf]


def selection_copy_fixtures(samples, *, include_fixed=True):
    from FormatFeed.fixtures import pdf_book

    directory = samples / "selection-copy"
    directory.mkdir()
    text = directory / "reader-copy-position.txt"
    text.write_text("Harbor SeaReader beacon.\n\nThe first light remains visible.\n", encoding="utf-8")
    horizontal = Path(shutil.copy2(samples / "en.epub", directory / "en.epub"))
    vertical = Path(shutil.copy2(samples / "ja-vertical.epub", directory / "ja-vertical.epub"))
    pdf = directory / "reader-copy-fixed.pdf"
    pdf.write_bytes(pdf_book("Selection Copy Fixed", [
        ("Lighthouse", ("Starting signal on the shore.",)),
        ("Lighthouse", ("Final signal at the dock.",)),
    ], page_labels=("iii", "A5")))
    metadata = [
        {"name": text.stem, "title": text.stem, "author": "Ada Marin"},
        {"name": horizontal.stem, "title": "Harbor Reading Log", "author": "Elin Rowan"},
        {"name": vertical.stem, "title": "港の縦書き日誌", "author": "潮見 文"},
        {"name": pdf.stem, "title": pdf.stem, "author": "Ivo Shore"},
    ]
    (directory / "manifest.json").write_text(json.dumps(metadata, ensure_ascii=False), encoding="utf-8")
    books = [text, horizontal, vertical, pdf]
    if include_fixed:
        books.append(fixed_epub_selection_fixtures(samples)[0])
    return books


def pdf_note_fallback_fixture(directory):
    from FormatFeed.fixtures import pdf_book

    repeated = "Harbor vessels record departure signals near the northern wharves."
    anchor = "Harbor vessels report the AnchorBeacon near the northern wharves."
    packed_lines = " ".join([repeated] * 15 + [anchor] + [repeated] * 16)
    path = directory / "reader-note-clipped.pdf"
    path.write_bytes(pdf_book("Clipped Note", [
        ("Dense harbor log", (packed_lines,)),
        ("Second page", ("The next watch begins.",)),
    ]))
    return path


def prepare_series_overview(device, label, app, sample):
    sim("install", device, str(app))
    shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    shelf.mkdir(parents=True, exist_ok=True)
    books = []
    original = sample.read_bytes()
    def add_volume(number, position, volume):
        title = f"Harbor Series {number:02}" if number else "Bay Series"
        whole, _, fraction = position.partition(".")
        key = whole.zfill(10) + (".D" + fraction if fraction else "")
        data = io.BytesIO(original)
        with ZipFile(data, "a") as book:
            book.comment = volume.encode("utf-8")
        content = data.getvalue()
        digest = hashlib.sha256(content).hexdigest()
        filename = digest + ".epub"
        (shelf / filename).write_bytes(content)
        books.append({"id": digest, "filename": filename, "title": volume, "author": "SeaReader QA",
                      "format": "EPUB", "imported": 0, "favorite": False,
                      "series": [{"key": f"qa-series-{number:02}", "name": title,
                                  "position": {"label": position, "sortKey": key}}]})

    add_volume(0, "1", "Dock Volume 00")
    for part in range(2, 53):
        add_volume(0, str(part), f"Part {part:02}")
    for number in range(1, 49):
        # Deliberately import the extra volumes out of order.
        add_volume(number, "2", f"Finale {number:02}")
        add_volume(number, "1", f"Dock Volume {number:02}")
        add_volume(number, "1.5", f"Interlude {number:02}")
    with (shelf / "library.json").open("x", encoding="utf-8") as index:
        json.dump({"books": books, "collections": []}, index, ensure_ascii=False)
    print(f"{label} prepared 48 matching EPUB series plus one out-of-filter control", flush=True)


def prepare_shelf_drop_sources(ios):
    # Add the drag source to this disposable app only, beside the unchanged shelf drop target.
    source = ios / "Sources" / "SeaReaderApp.swift"
    code = source.read_text()
    landmark = "            .navigationTitle(selectedSeries?.name ?? selectedCollection?.name ??"
    if code.count(landmark) != 1:
        raise RuntimeError("Could not locate the native shelf for the drag fixtures")
    code = code.replace(landmark, "            .overlay(alignment: .bottomTrailing) { QAShelfDragSource() }\n" + landmark)
    source.write_text(code)
    (ios / "Sources" / "QAShelfDragSource.swift").write_text('''import SwiftUI

struct QAShelfDragSource: View {
    var body: some View {
        HStack {
            source("PDF", identifier: "com.adobe.pdf")
            source("ODT", identifier: "org.oasis-open.opendocument.text")
        }
        .padding(12)
    }

    private func source(_ format: String, identifier: String) -> some View {
        Text("Drag \\(format)")
            .padding(10).background(.regularMaterial, in: Capsule())
            .accessibilityIdentifier("qa-shelf-drop-\\(format)")
            .onDrag {
                let filename = "harbor-notes.\\(format.lowercased())"
                let file = URL.documentsDirectory.appendingPathComponent("ShelfDropFixtures").appendingPathComponent(filename)
                let provider = NSItemProvider()
                provider.suggestedName = filename
                provider.registerFileRepresentation(forTypeIdentifier: identifier, fileOptions: [], visibility: .all) { complete in
                    complete(file, false, nil)
                    return nil
                }
                return provider
            }
    }
}
''', encoding="utf-8")
    generator = ROOT / "native/tests/FormatFeed/mobile_fixtures.py"
    subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(ios.parent)], check=True)
    return [ios / "Tests/Fixtures" / f"harbor-notes.{extension}" for extension in ("pdf", "odt")]


def prepare_shelf_drop_files(device, app, samples):
    sim("install", device, str(app))
    container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
    source = container / "Documents" / "ShelfDropFixtures"
    source.mkdir(parents=True)
    for sample in samples:
        shutil.copy2(sample, source / sample.name)


def verify_shelf_drop_bytes(device, label, samples):
    container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
    library = container / "Library/Application Support/SeaReader"
    books = json.loads((library / "library.json").read_text())["books"]
    originals = {hashlib.sha256(sample.read_bytes()).hexdigest(): sample for sample in samples}
    if sorted(book["id"] for book in books) != sorted(originals):
        raise RuntimeError(f"{label} did not retain exactly the two native drops")
    for book in books:
        sample = originals[book["id"]]
        if (library / book["filename"]).read_bytes() != sample.read_bytes():
            raise RuntimeError(f"{label} changed the bytes of {sample.name}")
    print(f"{label} verified original bytes for both native drops", flush=True)


def verify_filtered_import(device, label, app, test_plan, samples, work):
    book, = (source for source in samples if source.name == "en.epub")
    # With manual ordering the new book follows the eleven existing books.
    prepare_shelf_fixtures(device, label, app, [source for source in samples if source != book])
    with tempfile.TemporaryDirectory(dir=work) as temporary:
        folder = Path(temporary)
        duplicate, damaged = folder / "Renamed.epub", folder / "Broken.epub"
        shutil.copyfile(book, duplicate)
        damaged.write_bytes(b"PK\x03\x04")
        sources = [book, duplicate, damaged]
        build_exchange_fixture_provider(folder, books=sources)
        sim("install", device, str(folder / "ExchangeFixtures.app"))
        launch_book_provider(device, sources)
        log = work / f"{device}-filtered-import.log"
        recorded_run(["xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
                      "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                      "-collect-test-diagnostics", "never",
                      "-only-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/testFilteredLibraryImport",
                      "-resultBundlePath", str(work / f"{device}-filtered-import.xcresult")], log, label=label)
        if "APPLE_MULTILINGUAL_FILTERED_IMPORT_PASS" not in log.read_text().splitlines():
            raise RuntimeError(f"{label} did not verify the filtered library")
        verify_picker_result(device, label, samples, sources)


def book_provider_folder(device):
    return Path(sim("get_app_container", device, FIXTURE_BUNDLE_ID, "data")) / "Documents/Multilingual Books"


def launch_book_provider(device, samples):
    sim("launch", device, FIXTURE_BUNDLE_ID)
    folder = book_provider_folder(device)
    deadline = time.monotonic() + 15
    while not all((folder / file_picker_filename(source)).is_file() for source in samples):
        if time.monotonic() >= deadline:
            raise RuntimeError("The fixture app did not publish all multilingual samples")
        time.sleep(0.25)


def picker_library_snapshot(shelf, samples):
    # Report all discrepancies together. A leftover file alone isn't an indexed book.
    expected = {hashlib.sha256(source.read_bytes()).hexdigest(): source for source in samples}
    if len(expected) != len(samples):
        raise ValueError("Files fixtures must have distinct contents")
    index = shelf / "library.json"
    if index.is_symlink() or not index.is_file():
        raise ValueError("No regular Files library index")
    books = json.loads(index.read_text())["books"]
    installed = {row["id"] for row in books}
    missing = sorted(expected[digest].name for digest in expected.keys() - installed)
    unexpected = len(installed - expected.keys())
    duplicates = len(books) - len(installed)
    damaged = set()
    for row in books:
        digest = row["id"]
        if digest not in expected:
            continue
        source = expected[digest]
        # Only read a known fixture's canonical slot, never a path supplied by the index.
        slot = shelf / (digest + source.suffix)
        try:
            if (row.get("filename") != slot.name or slot.is_symlink() or not slot.is_file()
                    or slot.stat().st_size != source.stat().st_size
                    or hashlib.sha256(slot.read_bytes()).hexdigest() != digest):
                damaged.add(source.name)
        except OSError:
            damaged.add(source.name)
    if missing or unexpected or duplicates or damaged:
        return books, (f"rows={len(books)}/{len(expected)} missing={missing} unexpected={unexpected} "
                       f"duplicates={duplicates} invalid_originals={sorted(damaged)}")
    return books, None


@contextmanager
def report_files_failure(device, label, library_directory, samples):
    started = time.monotonic()
    try:
        yield
    except Exception:
        # XCTest can fail on the receipt before the normal checks run. Capture
        # evidence before the disposable simulator goes away, preserving the error.
        try:
            _, problem = picker_library_snapshot(library_directory(), samples)
            summary = problem or f"all {len(samples)} indexed originals match"
        except Exception as error:
            summary = f"shelf unavailable ({type(error).__name__})"
        provider = "unavailable"
        with suppress(Exception):
            duration = int(time.monotonic() - started) + 1
            lines = subprocess.check_output([
                "xcrun", "simctl", "spawn", device, "log", "show", "--last", f"{duration}s",
                "--style", "compact", "--predicate", 'process == "fileproviderd" AND eventMessage CONTAINS "-1005"',
            ], timeout=15, stderr=subprocess.DEVNULL)
            provider = sum(b"fileproviderd[" in line and b"-1005" in line for line in lines.splitlines())
        with suppress(Exception):
            print(f"{label} Files failure: {summary}, fileproviderd -1005 lines={provider}", flush=True)
        raise


def import_samples_from_files(device, label, app, test_plan, samples, work, *, from_home=False):
    sim("install", device, str(app))
    sim("install", device, str(work / "ExchangeFixtures.app"))
    launch_book_provider(device, samples)

    leftovers = {}

    def library_directory():
        # XCTest can relocate the app container when launching the test.
        return Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"

    def seed_unindexed_originals():
        # The picker is open and has not delivered anything to the app yet.
        shelf = library_directory()
        shelf.mkdir(parents=True, exist_ok=True)
        if (shelf / "library.json").exists():
            raise RuntimeError(f"{label} needs an empty shelf before the first Files import")
        for name in ("zh-hant-big5.txt", "ar-rtl.epub"):
            source, = (item for item in samples if item.name == name)
            data = bytearray(source.read_bytes())
            digest = hashlib.sha256(data).hexdigest()
            data[len(data) // 2] ^= 1
            slot = shelf / (digest + source.suffix)
            with slot.open("xb") as stream:
                stream.write(data)
            if slot.read_bytes() != data:
                raise RuntimeError(f"{label} could not stage incorrect bytes for {name}")
            leftovers[source] = slot.name
        print(f"{label} staged two unindexed originals during Files selection", flush=True)

    exchange = work / f"{device}-files-exchange"
    exchange.mkdir()
    test_plan = test_plan_with_environment(test_plan, device, {
        "SEAREADER_TEST_SHELF_EXCHANGE": str(exchange), "SEAREADER_TEST_HOME_IMPORT": "1" if from_home else "0",
    })
    log = work / f"{device}-files.log"
    with report_files_failure(device, label, library_directory, samples):
        recorded_run(["xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
                      "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                      "-collect-test-diagnostics", "never",
                      "-only-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/testSystemFilesBatchImport",
                      "-resultBundlePath", str(work / f"{device}-files.xcresult")], log, label=label,
                     shelf_exchange=(device, exchange), on_first_file_choice=None if from_home else seed_unindexed_originals)
        if f"APPLE_MULTILINGUAL_FILES_BATCH_SELECTED {len(samples)}" not in log.read_text().splitlines():
            raise RuntimeError(f"{label} did not complete the native Files selection")
        if from_home and "APPLE_HOME_ACTIONS_PASS" not in log.read_text().splitlines():
            raise RuntimeError(f"{label} did not finish Home search, appearance and return checks")
    verify_picker_result(device, label, samples, samples, from_home=from_home)
    if not from_home:
        if len(leftovers) != 2:
            raise RuntimeError(f"{label} did not stage both unindexed originals")
        shelf = library_directory()
        for source, filename in leftovers.items():
            if (shelf / filename).read_bytes() != source.read_bytes():
                raise RuntimeError(f"{label} retained stale bytes for {source.name}")
        print(f"{label} replaced two same-size unindexed originals during Files import", flush=True)


def verify_picker_result(device, label, samples, picked, *, from_home=False):
    container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
    shelf = container / "Library/Application Support/SeaReader"
    books, problem = picker_library_snapshot(shelf, samples)
    if problem:
        raise RuntimeError(f"{label} Files library mismatch: {problem}")
    if from_home and not any(row["format"] == "EPUB" and row["title"] == "Harbor Reading Log"
                             and row.get("opened") for row in books):
        raise RuntimeError(f"{label} did not open the English EPUB from Home search")
    folder = book_provider_folder(device)
    for source in picked:
        if (folder / file_picker_filename(source)).read_bytes() != source.read_bytes():
            raise RuntimeError(f"Files provider original changed for {source.name}")
    sizes = {source.stat().st_size for source in picked}
    digests = {hashlib.sha256(source.read_bytes()).hexdigest() for source in picked}
    for entry in (container / "tmp").rglob("*"):
        if entry.is_file() and entry.stat().st_size in sizes and hashlib.sha256(entry.read_bytes()).hexdigest() in digests:
            raise RuntimeError(f"{label} left a Files import copy in tmp: {entry.name}")
    print(f"{label} verified {len(samples)} library books with matching SHA-256, intact originals and no temporary copies", flush=True)


def check_upgrade_snapshot(expected, observed, active, *, repaginated=False):
    """Only a repaginated book may move its own end anchor during the UI round trip."""
    if active not in expected or expected.keys() != observed.keys():
        raise RuntimeError("Changed upgrade book set")
    for key, (anchor, marks) in expected.items():
        actual_anchor, actual_marks = observed[key]
        if actual_marks != marks:
            raise RuntimeError(f"Changed upgrade bookmarks or page notes in {key}")
        if not actual_anchor or (actual_anchor != anchor and not (key == active and repaginated)):
            raise RuntimeError(f"Changed upgrade reading position in {key}")


def check_txt_title_reflow(source, heading, before, after, old_anchor, new_anchor):
    """Known iPhone SE layout change, not a general waiver for changed page counts."""
    if (source.name not in {"en.txt", "ar-rtl.txt"} or
            before != f"第 38 页，共 38 页，{heading}" or after != f"第 37 页，共 37 页，{heading}"):
        raise RuntimeError(f"Unexpected TXT title reflow for {source.name}: {before} → {after}")
    text = source.read_text(encoding="utf-8")
    # Both saved page starts must be in the final three numbered paragraphs or closing line.
    start = len(text[:text.rindex("[2-33]") + len("[2-33]")].encode("utf-16-le")) // 2
    end = len(text.rstrip().encode("utf-16-le")) // 2
    for anchor in (old_anchor, new_anchor):
        if not anchor or anchor.get("chapter") != 0 or not start <= anchor.get("offset", -1) < end:
            raise RuntimeError(f"Invalid TXT end anchor for {source.name}: {anchor}")
    if new_anchor["offset"] > old_anchor["offset"]:
        raise RuntimeError(f"Old TXT anchor no longer lies on the final page of {source.name}")


def verify_update(device, label, app, test_plan, previous, samples, work, *, txt_title=False):
    previous_app, previous_plan, bookmark_label = previous

    def test_phase(plan, test, phase, baseline=None):
        result = {}
        for sample in samples:
            run_id = f"{device}-{phase}-{sample.name}"
            sample_plan = test_plan_with_environment(plan, run_id, {
                "SEAREADER_TEST_UPDATE_SAMPLE": sample.name,
                "SEAREADER_TEST_BOOKMARK_LABEL": bookmark_label,
            })
            log = work / f"{run_id}.log"
            recorded_run(["xcodebuild", "test-without-building", "-xctestrun", str(sample_plan),
                          "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                          f"-only-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/{test}",
                          "-resultBundlePath", str(work / f"{run_id}.xcresult")], log, label=label)
            rows = re.findall(rf"^APPLE_MULTILINGUAL_UPDATE_{phase} (\S+) (.+)$", log.read_text(), re.MULTILINE)
            if len(rows) != 1 or rows[0][0] != sample.name:
                raise RuntimeError(f"{label} did not verify {sample.name} in upgrade phase {phase}")
            if phase == "AFTER" and f"APPLE_UPGRADE_NOTE_PASS {sample.name}" not in log.read_text().splitlines():
                raise RuntimeError(f"{label} did not reopen the upgraded note for {sample.name}")
            if phase == "AFTER" and f"APPLE_UPGRADE_SELECTION_PASS {sample.name}" not in log.read_text().splitlines():
                raise RuntimeError(f"{label} did not reopen the upgraded selection for {sample.name}")
            if sample.name in result:
                raise RuntimeError(f"{label} repeated {sample.name} in upgrade phase {phase}")
            result[sample.name] = rows[0][1]
            if baseline is not None:
                observed = saved_books()
                active = hashlib.sha256(sample.read_bytes()).hexdigest()
                # The final folio comparison below separately checks the authored page and chapter.
                reflow = sample.name == "ja-vertical.epub" and before[sample.name] != result[sample.name]
                if txt_title:
                    heading = next(item["headings"][1] for item in manifest if item["name"] == sample.stem)
                    old_anchor, new_anchor = baseline[active][0], observed[active][0]
                    check_txt_title_reflow(sample, heading, before[sample.name], result[sample.name],
                                           old_anchor, new_anchor)
                    print(f"{label} {sample.name} final page UTF-16 start {old_anchor['offset']} → {new_anchor['offset']}", flush=True)
                    reflow = True
                try:
                    check_upgrade_snapshot(baseline, observed, active, repaginated=reflow)
                except RuntimeError as error:
                    raise RuntimeError(f"{label} after reopening {sample.name}: {error}") from error
                baseline = observed
                print(f"{label} verified {len(observed)} saved reading states after {sample.name}", flush=True)
        return result

    def saved_books():
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        if len(books) != len(samples) or {book["id"] for book in books} != set(selections):
            raise RuntimeError(f"{label} did not preserve the upgraded book set")
        for book in books:
            with (shelf / book["filename"]).open("rb") as original:
                if hashlib.file_digest(original, "sha256").hexdigest() != book["id"]:
                    raise RuntimeError(f"{label} changed the imported original {book['filename']}")
            if book.get("highlights") != [selections[book["id"]]]:
                raise RuntimeError(f"{label} changed the selection note in {book['filename']}")
        return {book["id"]: (book.get("sourcePosition"), book.get("marks", [])) for book in books}

    import_samples(device, previous_app, samples)
    # Seed a separate unpainted selection while the old app is stopped. The
    # old app must decode and save it alongside the UI-created page note.
    manifest = json.loads(samples[0].with_name("manifest.json").read_text())
    selections = {}
    for source in samples:
        row = next(item for item in manifest if item["name"] == source.stem)
        chapter, offset, quote = 1, 0, row["headings"][1]
        if source.suffix == ".txt":
            # TXT headings are navigation entries in a single UTF-16 text stream.
            chapter, quote = 0, row["second"]
            text = source.read_text(encoding=row["encoding"])
            offset = len(text[:text.index(quote)].encode("utf-16-le")) // 2
        selections[hashlib.sha256(source.read_bytes()).hexdigest()] = dict(
            id=str(uuid.uuid4()).upper(), chapter=chapter, offset=offset, quote=quote,
            note="SelectionMemo" + "".join(c for c in source.stem if c.isalpha()), noteOnly=True
        )
    database = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader/library.json"
    library = json.loads(database.read_text())
    for book in library["books"]:
        book["highlights"] = [selections[book["id"]]]
    database.write_text(json.dumps(library, ensure_ascii=False))
    print(f"{label} imported {len(samples)} files into the previous app with matching SHA-256", flush=True)
    before = test_phase(previous_plan, "testPrepareReadingForInPlaceUpdate", "BEFORE")
    previous_positions = saved_books()
    for sample in samples:
        _, marks = previous_positions[hashlib.sha256(sample.read_bytes()).hexdigest()]
        expected_note = "UpgradeMemo" + "".join(c for c in sample.stem if c.isalpha())
        if len(marks) != 1 or marks[0].get("note") != expected_note:
            raise RuntimeError(f"{label} did not persist the opening note for {sample.name}")
    expected_ids = {hashlib.sha256(source.read_bytes()).hexdigest() for source in samples}
    if set(previous_positions) != expected_ids or not all(
        anchor and len(marks) == 1 and marks[0].get("id") and not marks[0].get("noteOnly")
        for anchor, marks in previous_positions.values()
    ):
        raise RuntimeError(f"{label} did not save the source anchors and bookmarks in the old library")

    sim("install", device, str(app))
    digest = installed_executable_hash(device, app)
    if digest == hashlib.sha256((previous_app / "SeaReader").read_bytes()).hexdigest():
        raise RuntimeError("Replacement must have a different executable")
    if saved_books() != previous_positions:
        raise RuntimeError(f"{label} did not retain saved anchors and bookmarks across installation")
    print(f"{label} installed replacement executable SHA-256 {digest}", flush=True)

    after = test_phase(test_plan, "testRestoreReadingAfterInPlaceUpdate", "AFTER", previous_positions)
    for name, previous_folio in before.items():
        current_folio = after[name]
        if txt_title:
            # Already checked both exact device folios, chapter and anchors after each UI round trip.
            print(f"{label} verified TXT reflow {name}: {previous_folio} → {current_folio}", flush=True)
            continue
        if current_folio == previous_folio:
            continue
        if name == "ja-vertical.epub":
            # Layout changes can repaginate the same verified end of the chapter.
            # Keep the authored page label and chapter stable, and require the last folio in both builds.
            last_folios = [
                re.fullmatch(r"第 (?:\d+[–-])?(\d+) 页，共 \1 页(，原书 .+)", folio)
                for folio in (previous_folio, current_folio)
            ]
            if all(last_folios) and last_folios[0][2] == last_folios[1][2]:
                print(f"{label} repaginated {name} at the same authored location: "
                      f"{previous_folio} → {current_folio}", flush=True)
                continue
        raise RuntimeError(f"{label} changed the reading folio for {name}: {previous_folio} → {current_folio}")


def file_picker_filename(source):
    # Files can hide extensions. Give EPUBs basenames distinct from the matching TXT samples.
    return f"{source.stem}-EPUB.epub" if source.suffix == ".epub" else source.name


def fixed_svg_epub_fixture(fixtures):
    from FormatFeed.fixtures import archive, epub_book

    with ZipFile(io.BytesIO(epub_book())) as original:
        parts = {name: original.read(name) for name in original.namelist()}
    title = "SVG Fixed Harbor"
    parts["EPUB/package.opf"] = parts["EPUB/package.opf"].replace(
        b"Harbor Notes", title.encode()
    ).replace(
        b"</metadata>", b'<meta property="rendition:layout">pre-paginated</meta></metadata>'
    )
    for page in (1, 2):
        chapter = f"chapter-{page}"
        parts["EPUB/package.opf"] = parts["EPUB/package.opf"].replace(
            f'href="{chapter}.xhtml" media-type="application/xhtml+xml"'.encode(),
            f'href="{chapter}.svg" media-type="image/svg+xml"'.encode(),
        )
        parts["EPUB/nav.xhtml"] = parts["EPUB/nav.xhtml"].replace(
            f"{chapter}.xhtml".encode(), f"{chapter}.svg".encode(),
        )
        del parts[f"EPUB/{chapter}.xhtml"]
    start = (
        '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
        'width="100%" height="100%" viewBox="20 40 480 640">'
        '<rect x="20" y="40" width="480" height="640" fill="#fcf4e5"/>'
        '<g font-family="serif" font-size="29" fill="#192735">'
    )
    parts["EPUB/chapter-1.svg"] = start + (
        '<text x="55" y="112">Harbor chart</text><text x="55" y="198">Tidal log 📖</text>'
        '<g transform="translate(12 18)"><text x="55" y="285">Harbor source marker.</text></g>'
        '<a xlink:href="chapter-2.svg"><text x="55" y="390">Author’s next sheet</text></a></g></svg>'
    )
    parts["EPUB/chapter-2.svg"] = start + (
        '<text x="55" y="112">Second authored SVG sheet.</text>'
        '<g xml:lang="ja" style="writing-mode:vertical-rl">'
        '<text x="320" y="175">港の航海日記</text>'
        '<text x="160" y="175" style="text-underline-position:under left">灯台への道順</text></g></g></svg>'
    )
    source = fixtures / "fixed-svg-notes.epub"
    source.write_bytes(archive(list(parts.items()), first_stored=True))
    manifest = fixtures / "manifest.json"
    records = json.loads(manifest.read_text())
    records.append({"name": source.stem, "title": title})
    manifest.write_text(json.dumps(records))
    return source


def fixed_epub_selection_fixtures(fixtures, *, preview_link=False):
    from FormatFeed.fixtures import archive, epub_book

    with ZipFile(io.BytesIO(epub_book())) as base:
        original = {name: base.read(name) for name in base.namelist()}
    samples = []
    for format in ("xhtml", "svg"):
        title = f"Fixed Selection {format.upper()}"
        parts = original.copy()
        parts["EPUB/package.opf"] = (parts["EPUB/package.opf"].replace(b"Harbor Notes", title.encode())
            .replace(b"SeaReader Test Library", "李 海".encode())
            .replace(b"</metadata>", b'<meta property="rendition:layout">pre-paginated</meta></metadata>'))
        for page in (1, 2):
            chapter = f"EPUB/chapter-{page}"
            rows = [(112, "HarborArchive first glyphs"), (285, "HarborArchive second glyphs")] if page == 1 else [
                (285, "HarborArchive original selection")]
            if format == "svg":
                parts["EPUB/package.opf"] = parts["EPUB/package.opf"].replace(
                    f'chapter-{page}.xhtml" media-type="application/xhtml+xml"'.encode(),
                    f'chapter-{page}.svg" media-type="image/svg+xml"'.encode())
                parts["EPUB/nav.xhtml"] = parts["EPUB/nav.xhtml"].replace(
                    f"chapter-{page}.xhtml".encode(), f"chapter-{page}.svg".encode())
                del parts[chapter + ".xhtml"]
                text = "".join(f'<text x="55" y="{y}">{label}</text>' for y, label in rows)
                namespace = ''
                if preview_link and page == 1:
                    namespace = ' xmlns:xlink="http://www.w3.org/1999/xlink"'
                    text += ('<a xlink:href="chapter-2.svg">'
                             '<text x="55" y="445">Author final sheet</text></a>')
                parts[chapter + ".svg"] = (
                    f'<svg xmlns="http://www.w3.org/2000/svg"{namespace} width="100%" height="100%" viewBox="20 40 480 640">'
                    '<rect x="20" y="40" width="480" height="640" fill="#fcf4e5"/>'
                    f'<g font-family="serif" font-size="29" fill="#192735">{text}</g></svg>')
            else:
                text = "".join(f'<p style="position:absolute;left:35px;top:{y - 100}px;margin:0">{label}</p>'
                               for y, label in rows)
                if page == 1:
                    text += ('<p style="position:absolute;left:35px;top:268px;margin:0;visibility:hidden">'
                             'HarborArchive hidden duplicate</p>')
                parts[chapter + ".xhtml"] = (
                    '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Original sheet</title>'
                    '<meta name="viewport" content="width=480,height=640"/></head>'
                    '<body style="margin:0;background:#fcf4e5;color:#192735;font:29px serif">'
                    f'{text}</body></html>')
        source = fixtures / f"fixed-selection-{format}.epub"
        source.write_bytes(archive(list(parts.items()), first_stored=True))
        samples.append(source)
    return samples


@contextmanager
def fixed_preview_feed(source):
    book = source.read_bytes()
    book_path = "/fixed-selection-svg.epub"
    book_type = "application/epub+zip"

    class FixtureHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/feed.xml":
                body, media_type = feed, "application/rss+xml"
            elif self.path == book_path:
                body, media_type = book, book_type
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", media_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler) as server:
        base = f"http://127.0.0.1:{server.server_port}"
        feed = ('<rss version="2.0"><channel><title>Fixed Preview QA Catalog</title>'
                '<item><title>Fixed Selection SVG</title>'
                f'<enclosure url="{base}{book_path}" type="{book_type}" length="{len(book)}"/>'
                '</item></channel></rss>').encode()
        thread = Thread(target=server.serve_forever)
        thread.start()
        try:
            yield f"{base}/feed.xml"
        finally:
            server.shutdown()
            thread.join()


def epub_find_step_fixtures(fixtures):
    from dataclasses import replace
    from FormatFeed.fixtures import archive
    from FormatFeed.multilingual_fixtures import SAMPLES, epub_entries, xhtml

    _, fixed = fixed_epub_selection_fixtures(fixtures)
    sample = replace(next(item for item in SAMPLES if item.name == "en"), title="EPUB Find Step Ledger")
    entries = epub_entries(sample)
    first, second = sample.headings
    opening = f'<h1 id="opening">{first}</h1><p>Find step opening anchor.</p>'
    items = "".join(f"<p>Boundary marker A{number:03}. HarborStep follows the channel.</p>" for number in range(1, 251))
    entries["EPUB/chapter-1.xhtml"] = xhtml(first, opening + items, sample)
    entries["EPUB/chapter-2.xhtml"] = xhtml(second, f'<h1 id="opening">{second}</h1>'
        "<p>Crossing marker B251. HarborStep at the second dock.</p>"
        "<p>Crossing marker B252. HarborStep by the final signal.</p>", sample)
    reflow = fixtures / "epub-find-step.epub"
    reflow.write_bytes(archive(list(entries.items()), first_stored=True))
    return [fixed, reflow]


def fixed_epub_geometry_fixture(work, ios, fixtures):
    from FormatFeed.fixtures import archive

    subprocess.run([sys.executable, "-B", str(ROOT / "native/tests/FormatFeed/mobile_fixtures.py"),
                    "--native-root", str(work / "native")], check=True)
    with ZipFile(ios / "Tests/Fixtures/mobile-fixed-epub.epub") as original:
        parts = {name: original.read(name) for name in original.namelist()}
    nav = "EPUB/nav.xhtml"
    page_label = b'<li><a href="chapter-2.xhtml">12</a></li>'
    parts[nav] = parts[nav].replace(page_label, page_label + b'<li><a href="chapter-2.xhtml#ledger-note">27</a></li>')
    page = "EPUB/chapter-2.xhtml"
    parts[page] = parts[page].replace(b"height=900", b"height=1800").replace(
        b"</body>",
        b'<div id="ledger-note" style="position:absolute;left:128px;top:1440px;width:192px;height:72px;background:#e2e6f1;">'
        b'Ledger text</div><a href="chapter-1.xhtml" style="display:block;position:absolute;left:128px;top:1602px;'
        b'width:192px;height:72px;background:#e2e6f1;">Ledger link</a></body>')
    source = fixtures / "fixed-epub-geometry.epub"
    source.write_bytes(archive(list(parts.items()), first_stored=True))
    manifest = fixtures / "manifest.json"
    records = json.loads(manifest.read_text())
    records.append({"name": source.stem, "title": "Fixed EPUB Geometry QA"})
    manifest.write_text(json.dumps(records))
    return source


def prepare_fixed_geometry_notes(device, records):
    shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    index = shelf / "library.json"
    library = json.loads(index.read_text())
    book, = library["books"]
    notes = []
    for record in records:
        position = json.loads(record["position"])
        notes.append({
            "id": str(uuid.uuid4()), "page": position["page"] - 1, "quote": record["quotation"],
            "regions": [dict(zip(("x", "y", "width", "height"), rect)) for rect in position["rects"]],
            "note": record["note"], "windowsPosition": record["position"],
            **({"noteOnly": True} if record["highlight"] == "none" else {"style": record["highlight"]}),
        })
    book["fixedEPUBHighlights"] = notes
    index.write_text(json.dumps(library), encoding="utf-8")


def build_exchange_fixture_provider(work, *, books=(), fixed_epub=None, epub_exchange_input=None, mixed_share=()):
    app = work / "ExchangeFixtures.app"
    app.mkdir()
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": FIXTURE_BUNDLE_ID, "CFBundleExecutable": "ExchangeFixtures",
        "CFBundleName": "Exchange Fixtures", "CFBundleDisplayName": "Exchange Fixtures",
        "CFBundleVersion": "1", "CFBundlePackageType": "APPL", "MinimumOSVersion": "18.0",
        "UIFileSharingEnabled": True, "LSSupportsOpeningDocumentsInPlace": True,
    }))
    for filename, value in (("QA-EPUB-Scroll.json", "scroll"), ("QA-EPUB-Page.json", "page")):
        (app / filename).write_text(json.dumps({
            "schema": "seareader.windows.reading-data", "version": 1,
            "exportedAt": "2026-12-08T00:00:00Z",
            "books": [], "readingPositions": [], "nativeEpubPositions": [],
            "bookmarks": [], "annotations": [], "recognizedPages": [], "collections": [],
            "collectionMemberships": [], "manualOrder": [],
            "readingGoals": {"days": [], "finishes": []},
            "preferences": {"epub-reading-mode": value},
        }), encoding="utf-8")
    if epub_exchange_input is not None:
        shutil.copyfile(epub_exchange_input, app / "QA-EPUB-Scroll.json")
    from_android = json.loads((ROOT / "native/tests/FormatFeed/epub-exchange/from-android.json").read_text())
    from_android["preferences"]["epub-reading-mode"] = "scroll"
    (app / "QA-Android-Reading.json").write_text(json.dumps(from_android), encoding="utf-8")
    bookmark, = from_android["bookmarks"]
    anchor = bookmark["position"]
    from_android["annotations"] = [
        dict(id=index, bookId=bookmark["bookId"], position=raw, quotation="", note=text, updatedAt=index, highlight="none")
        for index, (raw, text) in enumerate(((anchor, "First harbor note"),
                                            (anchor.replace("{", "{ ", 1), "Other harbor note")), 1)
    ]
    (app / "QA-Conflict.json").write_text(json.dumps(from_android), encoding="utf-8")
    # Merge notes independently of the reading position used by the subsequent scroll test.
    from_android["nativeEpubPositions"] = []
    (app / "QA-Merge.json").write_text(json.dumps(from_android), encoding="utf-8")
    from_android["annotations"][0]["note"] = "Later harbor note"
    (app / "QA-Repeat.json").write_text(json.dumps(from_android), encoding="utf-8")
    if fixed_epub is not None:
        payload = json.loads((app / "QA-EPUB-Page.json").read_text())
        digest = hashlib.sha256(fixed_epub.read_bytes()).hexdigest()
        title = "Fixed EPUB Geometry QA"
        payload["preferences"] = {}
        payload["books"] = [{"id": digest, "originalTitle": title, "title": title, "author": "",
                             "format": "epub", "importedAt": 0, "openedAt": None, "readingState": "none",
                             "continueHidden": False}]
        payload["annotations"] = [
            {"id": index, "bookId": digest, "position": json.dumps({"page": page, "rects": [[0.2, top, 0.3, 0.04]]},
                                                                  separators=(",", ":")),
             "quotation": quote, "note": note, "updatedAt": 0, "highlight": style}
            for index, page, top, quote, note, style in (
                (1, 2, 0.8, "Ledger text", "Imported from the desktop fixed page", "mint"),
                (2, 2, 0.89, "Ledger link", "Desktop note without paint", "none"),
                (3, 3, 0.8, "Missing page", "This annotation should be unmapped", "mint"))
        ]
        (app / "QA-Fixed-EPUB-Windows.json").write_text(json.dumps(payload), encoding="utf-8")
    shutil.copy2(ROOT / "native/tests/FormatFeed/epub-exchange/en.epub", app / "QA-Original.epub")
    (app / "QA-Truncated.json").write_bytes(b'{"schema":"seareader.windows.reading-data","version":1,')
    if books:
        folder = app / "Multilingual Books"
        folder.mkdir()
        for source in books:
            shutil.copy2(source, folder / file_picker_filename(source))
    if mixed_share:
        folder = app / "Mixed Share"
        folder.mkdir()
        for path in mixed_share:
            shutil.copy2(path, folder / path.name)
    source = work / "ExchangeFixtures.m"
    source.write_text("""#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
@interface ExchangeSender : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end
@implementation ExchangeSender
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *screen = [UIViewController new];
    screen.view.backgroundColor = UIColor.systemBackgroundColor;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"Share Reading JSON" forState:UIControlStateNormal];
    [button addTarget:self action:@selector(share:) forControlEvents:UIControlEventTouchUpInside];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [screen.view addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [button.centerXAnchor constraintEqualToAnchor:screen.view.centerXAnchor],
        [button.centerYAnchor constraintEqualToAnchor:screen.view.centerYAnchor]
    ]];
    self.window.rootViewController = screen;
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)share:(UIButton *)sender {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                            inDomains:NSUserDomainMask].firstObject;
    NSString *name = [NSUserDefaults.standardUserDefaults boolForKey:@"malformedFixture"]
        ? @"QA-Truncated.json" : @"QA-Android-Reading.json";
    BOOL oversized = [NSUserDefaults.standardUserDefaults boolForKey:@"oversizedFixture"];
    if (oversized) { name = @"QA-Oversized.JSON"; }
    BOOL book = [NSUserDefaults.standardUserDefaults boolForKey:@"bookFixture"];
    NSURL *file = [documents URLByAppendingPathComponent:book ? @"QA-Original.epub" : name];
    if (book && ![NSFileManager.defaultManager fileExistsAtPath:file.path]) {
        NSURL *original = [NSBundle.mainBundle URLForResource:@"QA-Original" withExtension:@"epub"];
        if (![NSFileManager.defaultManager copyItemAtURL:original toURL:file error:NULL]) return;
    }
    if (oversized) {
        [NSFileManager.defaultManager createFileAtPath:file.path contents:nil attributes:nil];
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:file.path];
        [handle truncateFileAtOffset:64 * 1024 * 1024 + 1];
        [handle closeFile];
    }
    NSItemProvider *provider;
    if (book && [NSUserDefaults.standardUserDefaults boolForKey:@"fallbackBookFixture"]) {
        NSURL *missing = [documents URLByAppendingPathComponent:@"QA-Unavailable.epub"];
        NSURL *requested = [documents URLByAppendingPathComponent:@"QA-Alternate-Requested.txt"];
        provider = [[NSItemProvider alloc] initWithItem:missing typeIdentifier:UTTypeFileURL.identifier];
        provider.suggestedName = file.lastPathComponent;
        [provider registerFileRepresentationForTypeIdentifier:UTTypeEPUB.identifier
                                                 fileOptions:NSItemProviderFileOptionOpenInPlace
            visibility:NSItemProviderRepresentationVisibilityAll loadHandler:^NSProgress *(void (^completion)(NSURL *, BOOL, NSError *)) {
                [NSData.data writeToURL:requested atomically:YES];
                completion(file, YES, nil);
                return nil;
            }];
    } else if (book || [NSUserDefaults.standardUserDefaults boolForKey:@"shareFileURL"]) {
        provider = [[NSItemProvider alloc] initWithItem:file typeIdentifier:UTTypeFileURL.identifier];
        provider.suggestedName = nil;
    } else {
        provider = [NSItemProvider new];
        provider.suggestedName = name;
        [provider registerFileRepresentationForTypeIdentifier:UTTypeJSON.identifier
                                                 fileOptions:NSItemProviderFileOptionOpenInPlace
            visibility:NSItemProviderRepresentationVisibilityAll loadHandler:^NSProgress *(void (^completion)(NSURL *, BOOL, NSError *)) {
                completion(file, YES, nil);
                return nil;
            }];
    }
    NSArray<NSItemProvider *> *providers = @[provider];
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"mixedShareFixture"]) {
        NSMutableArray<NSItemProvider *> *batch = [NSMutableArray new];
        NSURL *missing = [documents URLByAppendingPathComponent:@"Unavailable-Source.epub"];
        NSItemProvider *expired = [[NSItemProvider alloc] initWithItem:missing typeIdentifier:UTTypeFileURL.identifier];
        expired.suggestedName = @"Expired.epub";
        [batch addObject:expired];
        NSURL *folder = [NSBundle.mainBundle.resourceURL URLByAppendingPathComponent:@"Mixed Share" isDirectory:YES];
        for (NSString *name in @[@"zh-hant-big5.txt", @"ja-vertical.epub", @"ar-rtl.epub",
                                  @"renamed-big5.txt", @"truncated.epub"]) {
            NSURL *attachment = [folder URLByAppendingPathComponent:name];
            [batch addObject:[[NSItemProvider alloc] initWithItem:attachment typeIdentifier:UTTypeFileURL.identifier]];
        }
        providers = batch;
    }
    UIActivityItemsConfiguration *items = [UIActivityItemsConfiguration activityItemsConfigurationWithItemProviders:providers];
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItemsConfiguration:items];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self.window.rootViewController presentViewController:sheet animated:YES completion:nil];
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        NSFileManager *files = NSFileManager.defaultManager;
        NSURL *documents = [files URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
        for (NSString *name in @[@"QA-EPUB-Scroll", @"QA-EPUB-Page", @"QA-Android-Reading", @"QA-Conflict", @"QA-Truncated",
                                  @"QA-Merge", @"QA-Repeat",
                                  @"QA-Fixed-EPUB-Windows"]) {
            NSURL *source = [NSBundle.mainBundle URLForResource:name withExtension:@"json"];
            if (!source) continue;
            NSURL *target = [documents URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"json"]];
            if (![files fileExistsAtPath:target.path]) {
                NSError *error;
                if (![files copyItemAtURL:source toURL:target error:&error]) {
                    NSLog(@"Cannot stage exchange sample: %@", error);
                    return 1;
                }
            }
        }
        NSURL *books = [NSBundle.mainBundle URLForResource:@"Multilingual Books" withExtension:nil];
        if (books != nil) {
            NSURL *target = [documents URLByAppendingPathComponent:@"Multilingual Books" isDirectory:YES];
            if (![files fileExistsAtPath:target.path]) {
                NSError *error;
                if (![files copyItemAtURL:books toURL:target error:&error]) {
                    NSLog(@"Cannot publish multilingual samples: %@", error);
                    return 1;
                }
            }
        }
    }
    return UIApplicationMain(argc, argv, nil, NSStringFromClass(ExchangeSender.class));
}
""", encoding="utf-8")
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    subprocess.run(["xcrun", "--sdk", "iphonesimulator", "clang", "-isysroot", sdk,
                    "-target", f"{platform.machine()}-apple-ios18.0-simulator", "-framework", "UIKit",
                    "-framework", "Foundation", "-framework", "CoreFoundation",
                    "-framework", "UniformTypeIdentifiers", "-fobjc-arc",
                    str(source), "-o", str(app / "ExchangeFixtures")], check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True)


def export_shelf_screenshot(result, directory, prefix, work, theme):
    output = work / f"{prefix}-attachments"
    subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(result),
                    "--output-path", str(output)], check=True, capture_output=True)
    entries = json.loads((output / "manifest.json").read_text())
    matches = [output / attachment["exportedFileName"] for test in entries for attachment in test["attachments"]
               if attachment["suggestedHumanReadableName"].startswith(f"Shelf-{theme}")]
    if len(matches) != 1 or matches[0].suffix.lower() != ".png":
        raise RuntimeError(f"Expected one shelf screenshot for {prefix}: {matches}")
    shutil.copyfile(matches[0], directory / f"{prefix}.png")


def verify_shelf_layout(device, label, command, work, shelf_evidence=None, evidence_prefix=None):
    plan_index = command.index("-xctestrun") + 1
    base_plan = Path(command[plan_index])
    cases = (
        ("暖纸书房", "warm-paper", "grid", ("IMPORT_CANCEL", "FILTERS_PASS", "BOOK_MENU")),
        ("暖纸书房", "warm-paper-list", "list", ("LIST_MENU", "LIST_FAVORITE")),
        ("清透浅色", "cool-light", "grid", ()),
        ("墨色夜读", "ink-dark", "grid", ()),
    )
    for phase, category, test in (
        ("standard", "large", "testStandardShelfGrid"),
        ("large", "accessibility-extra-extra-extra-large", "testAccessibleShelfGrid"),
    ):
        sim("ui", device, "content_size", category)
        if sim("ui", device, "content_size") != category:
            raise RuntimeError(f"{label} did not retain the {category} system text size")
        for theme, slug, check, required in cases:
            run_id = f"{device}-{phase}-{slug}"
            phase_log = work / f"{run_id}.log"
            result = work / f"{run_id}.xcresult"
            phase_command = [*command[:-1], str(result),
                             f"-only-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/{test}"]
            phase_command[plan_index] = str(test_plan_with_environment(base_plan, run_id, {
                "SEAREADER_TEST_SHELF_THEME": theme, "SEAREADER_TEST_SHELF_CHECK": check,
            }))
            recorded_run(phase_command, phase_log, label=label)
            output = phase_log.read_text()
            styles = re.findall(rf"^APPLE_MULTILINGUAL_SHELF_GRID {phase} (\S+) \d+ [\d.,]+$", output, re.MULTILINE)
            if styles != [theme]:
                raise RuntimeError(f"{label} did not verify {theme} at {category}")
            missing = [step for step in required if f"APPLE_MULTILINGUAL_SHELF_{step} {phase}" not in output.splitlines()]
            if missing:
                raise RuntimeError(f"{label} did not complete the bookshelf actions at {category}: {missing}")
            if shelf_evidence is not None and check == "grid":
                export_shelf_screenshot(result, shelf_evidence, f"{evidence_prefix}-{phase}-{slug}", work, theme)


def test_plan_with_environment(test_plan, suffix, environment):
    plan = plistlib.loads(test_plan.read_bytes())
    if "TestConfigurations" in plan:
        targets = [target for config in plan["TestConfigurations"] for target in config["TestTargets"]]
    else:
        targets = [target for target in plan.values() if isinstance(target, dict) and "TestBundlePath" in target]
    if not targets:
        raise RuntimeError(f"Missing test targets for {suffix}")
    for target in targets:
        target.setdefault("EnvironmentVariables", {}).update(environment)
    updated = test_plan.with_name(f"{test_plan.stem}-{suffix}.xctestrun")
    updated.write_bytes(plistlib.dumps(plan))
    return updated


def verify_device(device, label, app, test_plan, samples, work, mode, previous=None, *, shelf_evidence=None,
                  evidence_prefix=None, maximum_text_size=False, epub_exchange_input=None):
    if mode == "import-visibility":
        verify_filtered_import(device, label, app, test_plan, samples, work)
        return
    if mode in ("files-import", "home-actions"):
        if mode == "home-actions":
            samples = [item for item in samples if item.name in {"en.epub", "ko.epub"}]
            if len(samples) != 2:
                raise RuntimeError("Home search needs both the English and Korean EPUBs")
        import_samples_from_files(device, label, app, test_plan, samples, work, from_home=mode == "home-actions")
        return
    if mode in ("large-text", "large-bookmark", "txt-title-upgrade") or maximum_text_size:
        category = "accessibility-extra-extra-extra-large"
        sim("ui", device, "content_size", category)
        if sim("ui", device, "content_size") != category:
            raise RuntimeError(f"{label} did not retain the maximum accessibility text size")
        print(f"{label} content size {category}", flush=True)
    if previous is not None:
        verify_update(device, label, app, test_plan, previous, samples, work, txt_title=mode == "txt-title-upgrade")
        return
    if mode == "cloud-browser":
        sim("install", device, str(app))
        digest = installed_executable_hash(device, app)
        print(f"{label} installed candidate executable SHA-256 {digest}", flush=True)
        plan = test_plan_with_environment(test_plan, device, {"SEAREADER_HOSTED_WORKOS_BROWSER": "1"})
        log = work / f"{device}.log"
        recorded_run(["xcodebuild", "test-without-building", "-xctestrun", str(plan),
                      "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                      "-collect-test-diagnostics", "never", "-resultBundlePath", str(work / f"{device}.xcresult"),
                      "-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/testHostedWorkOSAddress",
                      "-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/testHostedWorkOSPageCanBeReopenedAndCancelled"],
                     log, label=label)
        markers = log.read_text().splitlines()
        if "APPLE_MULTILINGUAL_HOSTED_WORKOS_ADDRESS_PASS" not in markers:
            raise RuntimeError(f"{label} did not check Safari address matching")
        if "APPLE_MULTILINGUAL_HOSTED_WORKOS_BROWSER_PASS" not in markers:
            raise RuntimeError(f"{label} did not complete the Safari sign-in round trip")
        return
    if mode == "system-theme":
        sim("ui", device, "appearance", "light")
    shared_exchange = mode is not None and mode.startswith("shared-exchange")
    geometry_mode = mode in FIXED_GEOMETRY_MODES
    geometry_roundtrip = mode == "fixed-epub-geometry-roundtrip"
    if mode == "annual-goals":
        prepare_shelf_fixtures(device, label, app, samples)
        container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        index_path = Path("Library/Application Support/SeaReader/library.json")
        shelf = json.loads((container / index_path).read_bytes())
        today = datetime.now()
        epoch = 978307200  # Date's 2001 reference instant
        january = datetime(today.year, 1, 1, 12).timestamp() - epoch
        for number, book in enumerate(shelf["books"], 1):
            book.update(title=f"Year Book {number}", finished=january + number)
        oldest = shelf["books"][0]
        oldest["rereads"] = [dict(id=str(uuid.uuid4()).upper(), started=january-60, finished=january+1)]
        (container / index_path).write_text(json.dumps(shelf))
        today_record = {today.date().isoformat(): {"milliseconds": 37000, "targetMinutes": 20}}
        preferences = container / "Library/Preferences" / f"{BUNDLE_ID}.plist"
        preferences.parent.mkdir(parents=True, exist_ok=True)
        preferences.write_bytes(plistlib.dumps({"mobileReadingDays": json.dumps(today_record).encode(),
                                               "mobileAnnualGoal": 4}))
    elif shared_exchange or mode in ("cloud-account", "reading-goals", "fixed-epub-preview-search"):
        sim("install", device, str(app))
        if mode == "reading-goals":
            # Only seed the disposable app's reading history. Check that changing the goal
            # doesn't replace the historical target or create records for blank days.
            container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
            preferences = container / "Library/Preferences" / f"{BUNDLE_ID}.plist"
            preferences.parent.mkdir(parents=True, exist_ok=True)
            earlier_days = {"2024-02-29": {"milliseconds": 180_000, "targetMinutes": 35}}
            preferences.write_bytes(plistlib.dumps({"mobileReadingDays": json.dumps(earlier_days).encode()}))
    elif mode == "shelf-drop":
        prepare_shelf_drop_files(device, app, samples)
    elif mode == "series-overview":
        prepare_series_overview(device, label, app, samples[0])
    elif geometry_mode or mode in ("reread-restart", "home-resume", "shelf-arrival-expiry", "continuous-source-sync", "bookmark-previews", "chapter-reading-order",
                 "progress-scrubber", "batch-shelf", "manage-shelf", "directory-scroll", "selection-note-retry",
                 "direct-selection-note", "reader-find-continuity", "selection-find", "selection-copy", "pdf-selection-note",
                 "pdf-find-step", "epub-find-step", "vertical-find-rotation", "vertical-finish", "epub-printed-find",
                 "rich-footnote", "fixed-epub-note", "fixed-svg-note", "fixed-svg-accessibility"):
        prepare_shelf_fixtures(device, label, app, samples, selection_notes=mode == "selection-note-retry",
                               home_resume=mode == "home-resume", saved_excerpts=mode == "selection-copy")
        if mode == "reread-restart":
            index = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader/library.json"
            snapshot = json.loads(index.read_text())
            book, = snapshot["books"]
            book.update(opened=10, finished=20, location=1, readingPageCount=2, sourcePosition=dict(chapter=1, offset=0))
            index.write_text(json.dumps(snapshot))
        if mode == "manage-shelf":
            index = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader/library.json"
            snapshot = json.loads(index.read_text())
            shelf_id = str(uuid.uuid4()).upper()
            members = [snapshot["books"][i]["id"] for i in (1, 0)]
            snapshot["collections"].append(dict(id=shelf_id, name="Port", bookIDs=members))
            snapshot["manualOrder"] = {"collection:" + shelf_id: members}
            index.write_text(json.dumps(snapshot))
    else:
        import_samples(device, app, samples)
        print(f"{label} imported {len(samples)} files with matching SHA-256", flush=True)
    if mode == "authored-vertical-note":
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        index = shelf / "library.json"
        snapshot = json.loads(index.read_text())
        book, = snapshot["books"]
        # A note across an authored link tests the independent hit regions while keeping the original EPUB untouched.
        book["highlights"] = [{"id": "C6DC61D5-C4D4-4D02-BA10-599C06C2BBBA", "chapter": 0, "offset": 8,
                               "quote": "読書注記冒頭 原書リンク 読み続き", "note": "Vertical source note", "noteOnly": True}]
        index.write_text(json.dumps(snapshot, ensure_ascii=False), encoding="utf-8")
    if shared_exchange or geometry_mode or mode in ("epub-exchange", "epub-export", "epub-roundtrip"):
        sim("install", device, str(work / "ExchangeFixtures.app"))
        sim("launch", device, FIXTURE_BUNDLE_ID)
        documents = Path(sim("get_app_container", device, FIXTURE_BUNDLE_ID, "data")) / "Documents"
        deadline = time.monotonic() + 15
        exchange_files = ["QA-EPUB-Scroll.json", "QA-EPUB-Page.json"]
        if mode == "epub-exchange":
            exchange_files.extend(["QA-Conflict.json", "QA-Merge.json", "QA-Repeat.json"])
        if geometry_mode:
            exchange_files.append("QA-Fixed-EPUB-Windows.json")
        while not all((documents / name).is_file() for name in exchange_files):
            if time.monotonic() >= deadline:
                raise RuntimeError(f"{label} fixture app did not publish both exchange files")
            time.sleep(0.25)
        if mode == "shared-exchange-mixed":
            # XCTest must start the sender with the mixed-batch launch arguments.
            # End the file preparation launch before the consumer goes foreground.
            sim("terminate", device, FIXTURE_BUNDLE_ID)
        if geometry_roundtrip:
            original = json.loads((documents / "QA-Fixed-EPUB-Windows.json").read_text())
            prepare_fixed_geometry_notes(device, original["annotations"][:2])
    if mode == "vertical-finish":
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        index = shelf / "library.json"
        library = json.loads(index.read_text())
        manual, authored = library["books"]
        manual.update(epubReadingLayout="连续滚动", wantToRead=True)
        authored.update(epubReadingLayout="自动", finished=1, rereads=[dict(id=str(uuid.uuid4()), started=2)])
        index.write_text(json.dumps(library))
    if mode == "stored-epub-flow":
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        index_file = shelf / "library.json"
        index = json.loads(index_file.read_text())
        book, = index["books"]
        book["epubReadingLayout"] = "连续滚动"
        index_file.write_text(json.dumps(index, ensure_ascii=False), encoding="utf-8")
    if mode == "bookmark-previews":
        root = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        index = root / "Library/Application Support/SeaReader/library.json"
        library = json.loads(index.read_text())
        original_marks = {}
        for book in library["books"]:
            chapter = 0 if book["format"] == "TXT" else 2
            book["marks"] = [dict(id=str(uuid.uuid4()).upper(), chapter=chapter, offset=offset, note="")
                             for offset in (0, 7, 8)]
            # Offsets 7 and 8 both preview the next line. The UI removes only the newline bookmark.
            original_marks[book["id"]] = [book["marks"][0], book["marks"][2]]
        index.write_text(json.dumps(library, ensure_ascii=False))
    if mode == "continuous-source-sync":
        root = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        index = root / "Library/Application Support/SeaReader/library.json"
        library = json.loads(index.read_text())
        for book in library["books"]:
            # An accepted cloud move has an exact source but no local page or viewport.
            # Both targets are mid-line, well below the start of a block.
            txt = book["format"] == "TXT"
            book.update(opened=100 if txt else 90,
                        sourcePosition=dict(chapter=0 if txt else 2, offset=1963 if txt else 563))
        index.write_text(json.dumps(library, ensure_ascii=False))
    shelf_exchange = None
    if mode in ("book-details", "batch-shelf", "manage-shelf", "bookmark-previews", "study-cards", "selection-note-retry", "direct-selection-note", "authored-vertical-note",
                "selection-copy", "pdf-selection-note", "rich-footnote", "fixed-epub-note", "fixed-svg-note",
                "fixed-svg-accessibility", "fixed-epub-selection", "shelf-arrival-expiry", "continuous-source-sync",
                "vertical-find-rotation", "vertical-finish", "reread-restart"):
        exchange = work / f"{device}-shelf-exchange"
        exchange.mkdir()
        shelf_exchange = (device, exchange)
        test_plan = test_plan_with_environment(test_plan, device, {"SEAREADER_TEST_SHELF_EXCHANGE": str(exchange)})
    digest = installed_executable_hash(device, app)
    print(f"{label} installed candidate executable SHA-256 {digest}", flush=True)
    log = work / f"{device}.log"
    command = ["xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
               "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
               "-resultBundlePath", str(work / f"{device}.xcresult")]
    if geometry_mode or mode in ("directory-scroll", "shelf-drop", "shelf-arrival-expiry", "home-resume", "reread-restart", "continuous-source-sync", "bookmark-previews",
                 "chapter-reading-order", "series-overview", "selection-note-retry",
                 "direct-selection-note", "authored-vertical-note", "reader-find-continuity", "selection-find", "selection-copy", "pdf-selection-note",
                 "fixed-epub-note", "fixed-svg-note", "fixed-svg-accessibility",
                 "fixed-epub-selection", "epub-find-step", "vertical-find-rotation", "vertical-finish", "pdf-find-step", "epub-printed-find", "fixed-epub-preview-search"):
        command.extend(("-collect-test-diagnostics", "never"))
    if mode in (None, "shelf-layout"):
        verify_shelf_layout(device, label, command, work, shelf_evidence, evidence_prefix)
        if mode == "shelf-layout":
            return
        sim("ui", device, "content_size", "large")
    for test in ("testStandardShelfGrid", "testAccessibleShelfGrid"):
        command.append(f"-skip-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/{test}")
    command.append(f"-{'only' if mode == 'large-bookmark' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/TouchHighlightTests/testMaximumSizeBookmarkActions")
    if mode == "highlights":
        command.append("-only-testing:SeaReaderMultilingualUITests/TouchHighlightTests")
    if mode == "page-roundtrip":
        traces = work / f"{device}-pages"
        traces.mkdir()
        command[command.index("-xctestrun") + 1] = str(test_plan_with_environment(
            test_plan, device, {"SEAREADER_PAGE_ROUNDTRIP": str(traces)}))
    if mode in ("reading", "page-roundtrip"):
        command.append("-only-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/testReleaseReading")
    command.append(f"-{'only' if mode == 'selection-find' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/ReaderSelectionFindTests")
    command.append(f"-{'only' if mode == 'selection-copy' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/ReaderSelectionCopyTests")
    command.append(f"-{'only' if mode == 'pdf-selection-note' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/PDFSelectionNoteTests")
    command.append(f"-{'only' if mode == 'pdf-find-step' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/PDFFindStepTests")
    command.append(f"-{'only' if mode == 'epub-printed-find' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/EPUBPrintedFindTests")
    command.append(f"-{'only' if mode == 'rich-footnote' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/RichFootnoteAcceptance")
    for specialty, test in (("fixed-epub-note", "testFixedPublicationSelectionNoteAtOriginalText"),
                            ("fixed-svg-note", "testStandaloneSVGSelectionNoteAtOriginalText"),
                            ("fixed-svg-accessibility", "testStandaloneSVGAccessibility"),
                            ("fixed-epub-selection", "testFixedXHTMLSelectionCopyAndFind"),
                            ("fixed-epub-selection", "testFixedSVGSelectionCopyAndFind"),
                            ("epub-find-step", "testFixedEPUBAdjacentSearchMatches"),
                            ("fixed-epub-preview-search", "testDownloadedFixedEPUBSearchRestoresPaintAndReturn")):
        command.append(f"-{'only' if mode == specialty else 'skip'}-testing:"
                       f"SeaReaderMultilingualUITests/FixedPublicationSelectionNoteTests/{test}")
    geometry_suite = "SeaReaderMultilingualUITests/FixedPublicationGeometryNoteTests"
    if geometry_mode:
        test = ("testExportFixedReadingDataAtAuthoredFragment" if geometry_roundtrip else
                "testWindowsGeometryWithNativeFilesAndFixedPages")
        command.append(f"-only-testing:{geometry_suite}/{test}")
    else:
        command.append(f"-skip-testing:{geometry_suite}")
    command.append(f"-{'only' if mode == 'cloud-account' else 'skip'}-testing:"
                   "SeaReaderMultilingualUITests/MobileCloudAccountTests")
    for specialty, test in (("reading-goals", "testSevenDaysAndDailyGoalSurviveRelaunch"),
                            ("annual-goals", "testAnnualBooksAndCorrectFinishDate")):
        command.append(f"-{'only' if mode == specialty else 'skip'}-testing:"
                       f"SeaReaderMultilingualUITests/MobileGoalsUITests/{test}")
    for specialty, test in {
        "directory": "testPrintedDirectoryJumpsToBody",
        "directory-scroll": "testReaderDirectoryRestoresScrolledChapterContext",
        "shelf-drop": "testDropsTypedBookRepresentationsIntoShelf",
        "series-overview": "testSeriesOverviewRestoresViewportThroughVolumeAndColdReturn",
        "home-resume": "testHomeResumeCardsAndReturn",
        "reread-restart": "testRestartActiveReread",
        "shelf-arrival-expiry": "testHomeArrivalExpiryAcrossColdLaunches",
        "continuous-source-sync": "testContinuousSourceSync",
        "bookmark-previews": "testBookmarkPreviews",
        "chapter-reading-order": "testChapterReadingOrder",
        "big5": "testBig5ManualEncodingSurvivesColdReopen",
        "direction": "testReadingPageEdges",
        "study-cards": "testEPUBStudyCardsAcrossLayouts",
        "large-text": "testLargeTextReading",
        "large-txt-import": "testLargeTXTImportColdReopen",
        "search": "testOriginalScriptSearch",
        "epub-find-step": "testReflowEPUBAdjacentSearchBatches",
        "vertical-find-rotation": "testVerticalFindRotation",
        "vertical-finish": "testVerticalScrollFinish",
        "reader-find-continuity": "testReaderFindRestoresSelectedRowAndBackAnchors",
        "progress-scrubber": "testProgressScrubber",
        "system-split": "testOriginalScriptSystemSplit",
        "appearance": "testMultilingualReaderFollowsPersistedLibraryAppearance",
        "system-theme": "testMultilingualReaderRespondsToSystemAppearance",
        "stored-epub-flow": "testStoredEPUBFlowControlsNativeReader",
        "epub-default": "testEPUBDefaultControlsNativeReader",
        "shared-exchange": "testReadingDataThroughSystemShare",
        "shared-exchange-cold": "testReadingDataThroughSystemShareThenTerminate",
        "shared-exchange-invalid": "testMalformedReadingDataThroughSystemShare",
        "shared-exchange-oversized": "testOversizedReadingDataThroughSystemShare",
        "shared-exchange-fallback": "testBookThroughAlternateSystemShareRepresentation",
        "shared-exchange-mixed": "testMixedMultilingualBooksThroughSystemShare",
        "epub-exchange": "testEPUBDefaultThroughSystemExchange",
        "epub-export": "testEPUBDefaultThroughSystemExport",
        "epub-roundtrip": "testEPUBDefaultThroughSystemRoundTrip",
        "txt-default": "testTXTDefaultControlsNativeReader",
        "reading-display": "testReadingDisplayPreferenceSurvivesRelaunch",
        "hardware-keyboard": "testHardwareKeyboardReaderCommands",
        "authored-vertical-note": "testAuthoredVerticalScrollNote",
        "book-details": "testBookDetailsRetainDraftAfterWriteFailure",
        "batch-shelf": "testOrganizeSelectedShelfBooks",
        "manage-shelf": "testManageActiveShelfAndRetryDeletion",
    }.items():
        command.append(f"-{'only' if mode == specialty else 'skip'}-testing:"
                       f"SeaReaderMultilingualUITests/MultilingualReadingTests/{test}")
    # File-picker scenarios install their own provider and use a different initial shelf.
    for test in ("testPrepareReadingForInPlaceUpdate", "testRestoreReadingAfterInPlaceUpdate",
                 "testSystemFilesBatchImport", "testFilteredLibraryImport"):
        command.append(f"-skip-testing:SeaReaderMultilingualUITests/MultilingualReadingTests/{test}")
    for format_name in ("TXT", "EPUB"):
        command.append(f"-{'only' if mode == 'selection-note-retry' else 'skip'}-testing:"
                       f"SeaReaderMultilingualUITests/MultilingualReadingTests/test{format_name}SelectionNoteRetry")
    for format_name in ("TXT", "EPUB", "VerticalEPUB", "Big5", "Arabic", "Chinese", "Korean"):
        command.append(f"-{'only' if mode == 'direct-selection-note' else 'skip'}-testing:"
                       f"SeaReaderMultilingualUITests/MultilingualReadingTests/test{format_name}DirectSelectionNote")
    if mode == "hardware-keyboard" and os.environ.get("SEAREADER_PROBE_READER_ESCAPE") == "1":
        plan_index = command.index("-xctestrun") + 1
        command[plan_index] = str(test_plan_with_environment(Path(command[plan_index]), device + "-escape", {
            "SEAREADER_PROBE_READER_ESCAPE": "1",
        }))
    recorded_run(command, log, label=label, appearance_device=device if mode == "system-theme" else None,
                 shelf_exchange=shelf_exchange)
    output = log.read_text()
    if mode == "page-roundtrip":
        from apple_page_roundtrip import verify_visits
        verify_visits(samples, traces, output, label, facing=label == DEVICES["ipad"][0])
        return
    if mode == "large-bookmark":
        if "APPLE_MAXIMUM_BOOKMARK_PASS note preserved" not in output:
            raise RuntimeError(f"{label} did not verify bookmark actions at maximum text size")
        print(f"{label} verified bookmark actions, preserved note and cold restarts at maximum text size", flush=True)
        return
    if mode == "annual-goals":
        if "APPLE_ANNUAL_GOALS_PASS" not in output:
            raise RuntimeError(f"{label} did not complete the seven-book goal test")
        # XCTest may move the data container when installing the test target.
        container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        saved = plistlib.loads((container / "Library/Preferences" / f"{BUNDLE_ID}.plist").read_bytes())
        if saved.get("mobileReadingEnabled") is not False or saved.get("mobileReadingCountPDF") is not False:
            raise RuntimeError(f"{label} did not retain both disabled tracking switches")
        if json.loads(saved["mobileReadingDays"]) != today_record or saved.get("mobileAnnualGoal") != 4:
            raise RuntimeError(f"{label} changed the elapsed time or goal")
        books = {book["id"]: book for book in json.loads((container / index_path).read_bytes())["books"]}
        if len(books) != 7:
            raise RuntimeError(f"{label} lost books after changing a finish date")
        for before in shelf["books"]:
            after = books[before["id"]]
            expected = datetime(today.year-1, 1, 1).timestamp() - epoch if before is oldest else before["finished"]
            if after["finished"] != expected or after.get("rereads") != before.get("rereads"):
                raise RuntimeError(f'{label} unexpected date or rereads for {before["title"]}: {after["finished"]}, expected {expected}')
        print(f"{label} confirmed seven books, one reread, prior-year correction, 37 seconds and tracking off", flush=True)
        return
    if mode == "reading-goals":
        if "APPLE_MULTILINGUAL_GOALS_PASS" not in output or "APPLE_GOAL_ENTRY_PASS" not in output:
            raise RuntimeError(f"{label} did not complete the native reading-goal round trip")
        container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        preferences = container / "Library/Preferences" / f"{BUNDLE_ID}.plist"
        # The simulator's preferences daemon can flush after the app has relaunched.
        deadline = time.monotonic() + 15
        while True:
            saved = plistlib.loads(preferences.read_bytes())
            history = json.loads(saved["mobileReadingDays"])
            if history != earlier_days:
                raise RuntimeError(f"{label} changed historical targets or persisted blank days: {history}")
            values = saved.get("mobileDailyGoal"), saved.get("mobileAnnualGoal")
            if values == (20, 365):
                break
            if time.monotonic() >= deadline:
                raise RuntimeError(f"{label} expected stored goals (20, 365), found {values}")
            time.sleep(0.25)
        print(f"{label} preserved leap-day history and verified direct entry, cancellation and 20 min / 365 books", flush=True)
        return
    if mode == "cloud-account":
        if "APPLE_MULTILINGUAL_NATIVE_WORKOS_ENTRY_PASS" not in output:
            raise RuntimeError(f"{label} did not open the native WorkOS account screen")
        return
    if geometry_mode:
        def current_book():
            shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
            book, = json.loads((shelf / "library.json").read_text())["books"]
            if (shelf / book["filename"]).read_bytes() != samples[0].read_bytes():
                raise RuntimeError(f"{label} rewrote the original EPUB file")
            return book

        completed = re.findall(r"^APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS (\S+)$", output, re.MULTILINE)
        expected = ["paint-link-and-return", "continuous-viewport"]
        if geometry_roundtrip:
            expected.append("fragment-bookmark")
        if completed != [*expected, "system-export"]:
            raise RuntimeError(f"{label} did not verify the fixed EPUB geometry note through the native reader and Files")
        imported = json.loads((documents / "QA-Fixed-EPUB-Windows.json").read_text())
        backup = (documents / "SeaReader-reading-data.json").read_bytes()
        exported = json.loads(backup)
        source_records = imported["annotations"][:2]
        records = exported["annotations"]
        if len(records) != len(source_records):
            raise RuntimeError(f"{label} exported {len(records)} fixed EPUB annotations instead of two")
        for record, entry in zip(records, source_records):
            for key in ("bookId", "position", "quotation", "highlight"):
                if record[key] != entry[key]:
                    raise RuntimeError(f"{label} did not preserve the exact Windows fixed EPUB {key}")
        if records[0]["note"] != "Edited on iOS at the same fixed page" or records[1]["note"] != source_records[1]["note"]:
            raise RuntimeError(f"{label} did not round-trip the edited and unpainted EPUB notes")
        book = current_book()
        if not geometry_roundtrip:
            return
        mark, = book["marks"]
        if mark["chapter"] != 1 or mark["offset"] <= 0:
            raise RuntimeError(f"{label} did not save a bookmark at the authored Page 2 fragment")
        page = {"bookId": book["id"], "position": "2"}
        if exported["readingPositions"] != [page] or [
            {key: row[key] for key in page} for row in exported["bookmarks"]
        ] != [page]:
            raise RuntimeError(f"{label} lost the bookmarked physical page reached through an authored fragment")
        print(f"{label} exported Page 2 progress and bookmark from a nonzero source offset", flush=True)
        print(f"{label} exported fixed EPUB reading data SHA-256 {hashlib.sha256(backup).hexdigest()}", flush=True)

        # The separate provider retains the actual export while SeaReader starts with only the original book.
        sim("uninstall", device, BUNDLE_ID)
        prepare_shelf_fixtures(device, label, app, samples)
        installed_executable_hash(device, app)
        restore_log = work / f"{device}-geometry-restore.log"
        recorded_run(["xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
                      "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                      "-collect-test-diagnostics", "never", "-resultBundlePath", str(restore_log.with_suffix(".xcresult")),
                      f"-only-testing:{geometry_suite}/testRestoreFixedReadingDataFromFiles"], restore_log, label=label)
        restored_phases = re.findall(r"^APPLE_MULTILINGUAL_FIXED_GEOMETRY_PASS (\S+)$", restore_log.read_text(), re.MULTILINE)
        if restored_phases != ["restored-resume", "restored-bookmark", "restored-geometry"]:
            raise RuntimeError(f"{label} did not restore all fixed EPUB reading data through Files")
        restored = current_book()
        restored_mark, = restored["marks"]
        if restored_mark["chapter"] != 1 or restored_mark["offset"] != 0:
            raise RuntimeError(f"{label} did not restore the Page 2 bookmark")
        for before, after in zip(book["fixedEPUBHighlights"], restored["fixedEPUBHighlights"], strict=True):
            if {key: value for key, value in before.items() if key != "id"} != {
                key: value for key, value in after.items() if key != "id"
            }:
                raise RuntimeError(f"{label} changed the restored fixed EPUB annotation")
        print(f"{label} restored Page 2 and both original-page annotations from its exact exported file", flush=True)
        return
    if mode == "fixed-epub-note":
        completed = re.findall(r"^APPLE_MULTILINGUAL_FIXED_NOTE_PASS (\S+)$", output, re.MULTILINE)
        if completed != ["anchored", "cold-reopen-and-paint", "authored-link"]:
            raise RuntimeError(f"{label} did not preserve the fixed EPUB note and its authored link")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if (shelf / book["filename"]).read_bytes() != samples[0].read_bytes():
            raise RuntimeError(f"{label} rewrote the original fixed EPUB archive")
        return
    if mode == "fixed-epub-selection":
        completed = re.findall(r"^APPLE_MULTILINGUAL_FIXED_SELECTION_PASS (\S+) (\S+)$", output, re.MULTILINE)
        expected = [(format, phase) for format in ("svg", "xhtml") for phase in (
            "copy", "translate", "same-result-reselect", "search-occurrences", "temporary-and-return", "zoomed")]
        if sorted(completed) != sorted([*expected, ("xhtml", "hidden-hit"), ("svg", "authored-link")]):
            raise RuntimeError(f"{label} did not verify fixed EPUB selection and individual search occurrences")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        for sample in samples:
            digest = hashlib.sha256(sample.read_bytes()).hexdigest()
            book, = (book for book in books if book["id"] == digest)
            if (shelf / book["filename"]).read_bytes() != sample.read_bytes() or book.get("highlights"):
                raise RuntimeError(f"{label} changed the fixed EPUB or persisted a temporary search highlight")
        return
    if mode == "pdf-find-step":
        if "APPLE_MULTILINGUAL_PDF_RESELECT_PASS 251 251 252" not in output:
            raise RuntimeError(f"{label} lost the PDF forward branch after reselecting the visible result")
        if "APPLE_MULTILINGUAL_PDF_FORWARD_PASS" not in output:
            raise RuntimeError(f"{label} did not restore the PDF selection on forward navigation")
        completed = re.findall(r"^APPLE_MULTILINGUAL_PDF_FIND_STEP_PASS (\S+)$", output, re.MULTILINE)
        if completed != ["first", "251-250-251", "252", "return-251-250-251-origin", "clear-and-reselect"]:
            raise RuntimeError(f"{label} did not restore the PDF batch, selection, or reader history: {completed}")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        source = samples[0].read_bytes()
        if (book["id"] != hashlib.sha256(source).hexdigest() or (shelf / book["filename"]).read_bytes() != source
                or book.get("pdfHighlights") or book.get("highlights")):
            raise RuntimeError(f"{label} changed the original PDF or turned temporary search results into notes")
        print(f"{label} verified both PDF result batches, rendered selections, history and original SHA-256", flush=True)
        return
    if mode == "epub-printed-find":
        completed = re.findall(r"^APPLE_MULTILINGUAL_PRINTED_FIND_PASS (\S+)$", output, re.MULTILINE)
        expected = ["selected-literal", "duplicate-chapters", "unicode-labels", "numeric-clear-body",
                    "vertical-ncx", "fixed-fragments"]
        if sorted(completed) != sorted(expected):
            raise RuntimeError(f"{label} did not complete the EPUB printed-page jumps and returns: {completed}")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        for sample in samples:
            source = sample.read_bytes()
            book, = (book for book in books if book["id"] == hashlib.sha256(source).hexdigest())
            if (shelf / book["filename"]).read_bytes() != source or book.get("highlights") or book.get("fixedEPUBHighlights"):
                raise RuntimeError(f"{label} changed {sample.name} or persisted temporary Find results as notes")
        print(f"{label} verified EPUB printed labels, literal text, numeric jumps and both fixed fragments", flush=True)
        return
    if mode == "vertical-find-rotation":
        forwarded = re.findall(r"^APPLE_MULTILINGUAL_VERTICAL_FORWARD_PASS (vertical-lr|vertical-rl)$", output, re.MULTILINE)
        if forwarded != ["vertical-lr", "vertical-rl"]:
            raise RuntimeError(f"{label} did not verify forward navigation in both vertical directions: {forwarded}")
        completed = re.findall(r"^APPLE_MULTILINGUAL_VERTICAL_FIND_PASS (vertical-lr|vertical-rl) ", output, re.MULTILINE)
        crossed = re.findall(r"^APPLE_MULTILINGUAL_VERTICAL_SCROLL_PASS (vertical-lr|vertical-rl) chapter=0 offset=[1-9]\d*$",
                             output, re.MULTILINE)
        if completed != ["vertical-lr", "vertical-rl"] or crossed != completed:
            raise RuntimeError(f"{label} did not verify both vertical Find sessions and chapter drags: {completed}, {crossed}")
    if mode == "epub-find-step":
        expected = ["fixed-touch", "reflow-batches"]
        completed = re.findall(r"^APPLE_MULTILINGUAL_EPUB_FIND_STEP_PASS (\S+)$", output, re.MULTILINE)
        cancellations = re.findall(r"^APPLE_MULTILINGUAL_EPUB_FIND_STEP_CANCEL (\S+)$", output, re.MULTILINE)
        if sorted(completed) != sorted(expected) or cancellations != ["fixed-query"]:
            raise RuntimeError(f"{label} did not step through the required EPUB text occurrences")
    if mode == "vertical-finish":
        if "APPLE_VERTICAL_REREAD_RESTART_PASS" not in output:
            raise RuntimeError(f"{label} did not restart the long vertical reread")
        passed = re.findall(r"^APPLE_MULTILINGUAL_VERTICAL_FINISH_PASS (rl|lr) chapter=(\d+) offset=(\d+)$", output, re.MULTILINE)
        if [(name, chapter) for name, chapter, _ in passed] != [("rl", "0"), ("lr", "1")]:
            raise RuntimeError(f"{label} did not finish both vertical books from their real leading columns: {passed}")
    if mode in ("epub-find-step", "vertical-find-rotation", "vertical-finish"):
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        for sample in samples:
            digest = hashlib.sha256(sample.read_bytes()).hexdigest()
            book, = (book for book in books if book["id"] == digest)
            if (shelf / book["filename"]).read_bytes() != sample.read_bytes() or book.get("highlights"):
                raise RuntimeError(f"{label} changed an EPUB original or persisted temporary search paint")
        return
    if mode == "fixed-epub-preview-search":
        phases = re.findall(r"^APPLE_MULTILINGUAL_FIXED_PREVIEW_SEARCH (\S+)$", output, re.MULTILINE)
        if phases != ["selected-original", "cold-current", "cold-origins", "authored-link", "close-and-no-import"]:
            raise RuntimeError(f"{label} did not complete the fixed EPUB preview search checkpoint flow")
        support = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support"
        source = samples[0].read_bytes()
        matches = [book for book in support.rglob("*.epub") if book.read_bytes() == source]
        if len(matches) != 1:
            raise RuntimeError(f"{label} expected exactly one original download copy after preview, found {matches}")
        print(f"{label} original downloaded EPUB SHA-256 {hashlib.sha256(source).hexdigest()}", flush=True)
        return
    if mode in ("fixed-svg-note", "fixed-svg-accessibility"):
        marker = "PASS" if mode == "fixed-svg-note" else "AX"
        completed = re.findall(rf"^APPLE_MULTILINGUAL_FIXED_SVG_{marker} (.+)$", output, re.MULTILINE)
        expected = (["anchored", "cold-reopen-and-paint", "authored-link", "vertical-cues-and-anchors"]
                    if mode == "fixed-svg-note"
                    else ["transformed=1 link=1", "bare=1", "annotations-edit"])
        if completed != expected:
            raise RuntimeError(f"{label} did not verify standalone SVG reader notes and navigation")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if (shelf / book["filename"]).read_bytes() != samples[0].read_bytes():
            raise RuntimeError(f"{label} rewrote the original SVG EPUB archive")
        return
    if mode == "rich-footnote":
        completed = re.findall(r"^APPLE_MULTILINGUAL_RICH_FOOTNOTE_PASS (\S+)$", output, re.MULTILINE)
        if sorted(completed) != ["fixed", "horizontal", "vertical"]:
            raise RuntimeError(f"{label} did not open, copy and close the shared footnote in all three layouts")
        return
    if mode == "selection-find":
        completed = re.findall(r"^APPLE_MULTILINGUAL_SELECTION_FIND_PASS (\S+)$", output, re.MULTILINE)
        if sorted(completed) != ["epub", "pdf", "txt", "vertical"]:
            raise RuntimeError(f"{label} did not verify native literal selection Find and return in all four formats")
        return
    if mode == "selection-copy":
        completed = re.findall(r"^APPLE_MULTILINGUAL_SELECTION_COPY_PASS (\S+)$", output, re.MULTILINE)
        if sorted(completed) != ["epub", "pdf", "txt", "vertical"]:
            raise RuntimeError(f"{label} did not verify native plain Copy and selection provenance in all four formats")
        excerpts = re.findall(r"^APPLE_MULTILINGUAL_SAVED_EXCERPT_PASS (\S+)$", output, re.MULTILINE)
        if sorted(excerpts) != ["epub", "fixed-xhtml", "pdf", "txt", "vertical"]:
            raise RuntimeError(f"{label} did not verify the saved excerpt clipboard for all five samples")
        return
    if mode == "pdf-selection-note":
        for marker in ("PDF_SELECTION_NOTE_PASS", "PDF_SELECTION_NOTE_STYLE_PRESERVED"):
            if f"APPLE_MULTILINGUAL_{marker}" not in output:
                raise RuntimeError(f"{label} did not verify {marker}")
        inline = re.findall(r"^APPLE_MULTILINGUAL_PDF_INLINE_NOTE_PASS (\S+)", output, re.MULTILINE)
        if sorted(inline) != ["clipped-text", "mint-zoomed", "unpainted-cold"]:
            raise RuntimeError(f"{label} did not open every saved PDF note from its original text")
        return
    if mode == "direct-selection-note":
        completed = re.findall(r"^APPLE_MULTILINGUAL_DIRECT_SELECTION_NOTE_PASS (\S+)$", output, re.MULTILINE)
        inline = re.findall(r"^APPLE_MULTILINGUAL_INLINE_SELECTION_NOTE_PASS (\S+)$", output, re.MULTILINE)
        if sorted(completed) != ["arabic", "big5", "chinese", "epub", "korean", "txt", "vertical"]:
            raise RuntimeError(f"{label} did not directly create and reopen all seven native selection notes")
        if sorted(inline) != ["arabic", "big5", "chinese", "epub", "korean", "txt", "vertical"]:
            raise RuntimeError(f"{label} did not reopen every saved selection note from its source")
        if "APPLE_MULTILINGUAL_INLINE_SELECTION_GESTURES_PASS vertical" not in output:
            raise RuntimeError(f"{label} did not preserve vertical long and double tap selection behavior")
        if "APPLE_MULTILINGUAL_DIRECT_SELECTION_NOTE_EXISTING_PASS txt" not in output:
            raise RuntimeError(f"{label} did not verify exact original selection and paint preservation")
        return
    if mode == "authored-vertical-note":
        completed = re.findall(r"^APPLE_MULTILINGUAL_AUTHORED_VERTICAL_NOTE_PASS (\S+)$", output, re.MULTILINE)
        if completed != ["warm-edit", "author-link-return", "cold-source"]:
            raise RuntimeError(f"{label} did not complete the authored vertical EPUB note and author-link checks")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if (shelf / book["filename"]).read_bytes() != samples[0].read_bytes():
            raise RuntimeError(f"{label} changed the source EPUB")
        print(f"{label} preserved the original authored vertical EPUB bytes", flush=True)
        return
    if mode == "chapter-reading-order":
        completed = re.findall(r"^APPLE_MULTILINGUAL_CHAPTER_ORDER (SINGLE|FACING|CONTINUOUS) markers=208\b", output, re.MULTILINE)
        if completed != ["FACING" if label.startswith("iPad") else "SINGLE", "CONTINUOUS"]:
            raise RuntimeError(f"{label} did not traverse all three chapters in both layouts: {completed}")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if (shelf / book["filename"]).read_bytes() != samples[0].read_bytes():
            raise RuntimeError(f"{label} changed the original EPUB during chapter traversal")
        return
    if mode == "bookmark-previews":
        if re.findall(r"^APPLE_DISTINCT_BOOKMARK_PASS ([TE])$", output, re.MULTILINE) != ["T", "E"]:
            raise RuntimeError(f"{label} did not distinguish and remove the correct same-page bookmark")
        if re.findall(r"^APPLE_BOOKMARK_NAME_PASS ([TE])$", output, re.MULTILINE) != ["T", "E"]:
            raise RuntimeError(f"{label} did not rename, reopen, cancel and clear both bookmarks independently of notes")
        stages = re.findall(r"^APPLE_BOOKMARK_PREVIEW_PASS ([TE]) (\d+) \d+$", output, re.MULTILINE)
        if stages != [("T", "18"), ("E", "18"), ("T", "30"), ("E", "30")]:
            raise RuntimeError(f"{label} did not check both same-page bookmarks after reflow: {stages}")
        if re.findall(r"^APPLE_BOOKMARK_EDIT_PASS ([TE]) \d+$", output, re.MULTILINE) != ["T", "E"]:
            raise RuntimeError(f"{label} did not check the saved page notes after reopening and changing pages")
        if re.findall(r"^APPLE_BOOKMARK_COLD_NOTE_PASS ([TE])$", output, re.MULTILINE) != ["T", "E"]:
            raise RuntimeError(f"{label} did not locate both notes after removing bookmarks and restarting")
        if re.findall(r"^APPLE_BOOKMARK_TOOLBAR_RESET_PASS ([TE])$", output, re.MULTILINE) != ["T", "E"]:
            raise RuntimeError(f"{label} did not reset annotation queries and filters on both toolbar reopens")
        if re.findall(r"^APPLE_BOOKMARK_RETRY_PASS ([TE])$", output, re.MULTILINE) != ["T", "E"]:
            raise RuntimeError(f"{label} did not retry the failed writes and restore both bookmarks")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        for sample in samples:
            source = sample.read_bytes()
            book, = (row for row in books if row["id"] == hashlib.sha256(source).hexdigest())
            chapter = 0 if book["format"] == "TXT" else 2
            first, second = original_marks[book["id"]]
            note = "81008" if book["format"] == "TXT" else "83008"
            standalone = book["marks"][-1]
            if (standalone["id"] in (first["id"], second["id"]) or
                    standalone["chapter"] != chapter or standalone["offset"] <= 8):
                raise RuntimeError(f"{label} standalone note lost its anchor or identity: {standalone}")
            expected = [first, dict(second, note=note, bookmarkLabel=""),
                        dict(id=standalone["id"], chapter=chapter, offset=standalone["offset"], note=note + "9", noteOnly=True)]
            if (book["sourcePosition"] != dict(chapter=chapter, offset=8) or
                    book["marks"] != expected or
                    (shelf / book["filename"]).read_bytes() != source):
                raise RuntimeError(f"{label} changed data in {sample.name} at {book.get('sourcePosition')}, "
                                   f"expected {expected}, found {book['marks']}")
            print(f"{label} {sample.name} kept both bookmark IDs, the note at 8 and an independent page note", flush=True)
        return
    if mode == "continuous-source-sync":
        saved = re.findall(r"^APPLE_MULTILINGUAL_CONTINUOUS_SYNC (TXT|EPUB) (\d+) (\d+)", output, re.MULTILINE)
        if len(saved) != 2 or {row[0] for row in saved} != {"TXT", "EPUB"}:
            raise RuntimeError(f"{label} did not verify both continuous anchors: {saved}")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        for sample in samples:
            fmt = sample.suffix[1:].upper()
            book, = (row for row in books if row["format"] == fmt)
            _, chapter, offset = next(row for row in saved if row[0] == fmt)
            if (book["sourcePosition"] != dict(chapter=int(chapter), offset=int(offset)) or
                    (shelf / book["filename"]).read_bytes() != sample.read_bytes()):
                raise RuntimeError(f"{label} changed the {fmt} anchor or original on cold resume")
        return
    if mode == "shelf-arrival-expiry":
        stages = re.findall(r"^APPLE_MULTILINGUAL_ARRIVAL_PASS (\S+)", output, re.MULTILINE)
        if stages != ["pinned", "cold-pinned", "foreground-expired", "cold-expired"]:
            raise RuntimeError(f"{label} did not cover each side of the arrival deadline: {stages}")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        if len(books) != len(samples):
            raise RuntimeError(f"{label} lost or duplicated a book while refreshing the home shelf")
        for sample in samples:
            source = sample.read_bytes()
            book, = (book for book in books if book["id"] == hashlib.sha256(source).hexdigest())
            if (shelf / book["filename"]).read_bytes() != source:
                raise RuntimeError(f"{label} changed {sample.name} while refreshing the home shelf")
        print(f"{label} verified Added Today and shelf order before and after expiry, including cold launches", flush=True)
        return
    if mode == "reread-restart":
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if ("APPLE_REREAD_RESTART_PASS" not in output or book["rereads"] or book["finished"] != 20
                or book["sourcePosition"] != dict(chapter=1, offset=0) or (book["location"], book["readingPageCount"]) != (1, 2)
                or (shelf / book["filename"]).read_bytes() != samples[0].read_bytes()):
            raise RuntimeError(f"{label} did not restore the original page after cancelling the restarted reread")
        print(f"{label} APPLE_REREAD_RESTART_PASS original restored on page 2/2", flush=True)
        return
    if mode == "home-resume":
        if "APPLE_MULTILINGUAL_HOME_RESUME_PASS" not in output.splitlines():
            raise RuntimeError(f"{label} did not verify home resume and return")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        books = json.loads((shelf / "library.json").read_text())["books"]
        for sample in samples:
            source = sample.read_bytes()
            book, = (row for row in books if row["id"] == hashlib.sha256(source).hexdigest())
            if (shelf / book["filename"]).read_bytes() != source:
                raise RuntimeError(f"{label} changed {sample.name} on resume")
            if sample.stem == "en" and book["opened"] <= 100:
                raise RuntimeError(f"{label} did not open {sample.name} from the full list")
            if sample.name == "en.txt" and book["sourcePosition"] != dict(chapter=0, offset=source.index(b"[1-09]")):
                raise RuntimeError(f"{label} lost the TXT anchor after local pagination")
            if sample.name == "en.epub" and book["sourcePosition"]["chapter"] != 1:
                raise RuntimeError(f"{label} lost the EPUB chapter on resume")
        return
    if mode == "shelf-drop":
        if re.findall(r"^APPLE_MULTILINGUAL_TYPED_DROP_PASS (\w+)$", output, re.MULTILINE) != ["PDF", "ODT"]:
            raise RuntimeError(f"{label} did not complete both native drag gestures")
        verify_shelf_drop_bytes(device, label, samples)
        return
    if mode == "series-overview":
        if ("APPLE_MULTILINGUAL_SERIES_OVERVIEW_PASS" not in output or
                "APPLE_SERIES_PADDED_SEARCH_PASS" not in output or
                "APPLE_SERIES_VOLUME_POSITION_PASS" not in output or
                "APPLE_SERIES_DETAILS_PASS" not in output):
            raise RuntimeError(f"{label} did not complete the native series viewport checks")
        container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        preferences = container / "Library/Preferences" / f"{BUNDLE_ID}.plist"
        checkpoint = json.loads(plistlib.loads(preferences.read_bytes())["mobileLastReaderShelf"])
        anchor = checkpoint.get("seriesOverviewAtTop", "")
        if checkpoint.get("seriesOverviewSearch") != " h " or not re.fullmatch(r"qa-series-[1-4]\d", anchor):
            raise RuntimeError(f"{label} did not persist the filtered series viewport with its resume checkpoint")
        print(f"{label} persisted filtered series viewport {anchor} in its resume checkpoint", flush=True)
        return
    if mode == "directory-scroll":
        if "APPLE_MULTILINGUAL_DIRECTORY_VIEWPORT_PASS" not in output:
            raise RuntimeError(f"{label} did not complete the native directory viewport checks")
        if label.startswith("iPad") and "APPLE_MULTILINGUAL_INDEPENDENT_SIDEBARS_PASS" not in output:
            raise RuntimeError(f"{label} did not restore independent library and contents visibility")
        return
    if mode == "reader-find-continuity":
        if "APPLE_FIND_HISTORY_KEYS_PASS 281 271 opening opening 271 281 281" not in output:
            raise RuntimeError(f"{label} did not traverse the replacement branch and both boundaries by keyboard")
        if "APPLE_MULTILINGUAL_FIND_FORWARD_PASS opening 271 291 271 281 271 281" not in output:
            raise RuntimeError(f"{label} did not verify forward navigation and replacing the old branch")
        if "APPLE_MULTILINGUAL_FIND_RESELECT_PASS 271 271 291 271" not in output:
            raise RuntimeError(f"{label} lost forward history after reselecting the active result")
        if "APPLE_MULTILINGUAL_FIND_CONTINUITY_PASS" not in output:
            raise RuntimeError(f"{label} did not restore the selected search result and both reader anchors")
        return
    if mode == "manage-shelf":
        if "APPLE_MULTILINGUAL_SHELF_MANAGEMENT_PASS" not in output:
            raise RuntimeError(f"{label} did not verify active shelf rename and delete recovery")
        return
    if mode == "batch-shelf":
        if not all(marker in output for marker in ("APPLE_MULTILINGUAL_BATCH_SHELF_PASS",
                                                    "APPLE_MULTILINGUAL_BATCH_READD_PASS",
                                                    "APPLE_MULTILINGUAL_BATCH_NAME_RETRY_PASS")):
            raise RuntimeError(f"{label} did not verify batch organization, manual order and duplicate name retry")
        return
    if mode == "book-details":
        languages = re.findall(r"^APPLE_MULTILINGUAL_BOOK_DETAILS_RETRY_PASS (\S+)$", output, re.MULTILINE)
        if languages != ["zh-Hans", "en", "ja"]:
            raise RuntimeError(f"{label} did not verify saving book details in all three interface languages")
        return
    if mode == "selection-note-retry":
        formats = re.findall(r"^APPLE_MULTILINGUAL_SELECTION_NOTE_RETRY_PASS (\w+)$", output, re.MULTILINE)
        if sorted(formats) != ["EPUB", "TXT"]:
            raise RuntimeError(f"{label} did not retain and retry both native text selection-note drafts")
        return
    if mode == "hardware-keyboard":
        if "APPLE_BOOKMARK_SHORTCUTS_PASS" not in output:
            raise RuntimeError(f"{label} did not complete keyboard bookmark and note checks")
        if "APPLE_MULTILINGUAL_HARDWARE_KEYBOARD_PASS" not in output:
            raise RuntimeError(f"{label} did not complete the hardware keyboard reader commands")
        return
    if mode == "shared-exchange-mixed":
        if "APPLE_MULTILINGUAL_MIXED_SHARE_PASS" not in output:
            raise RuntimeError(f"{label} did not complete repeated mixed system share")
        shelf = (Path(sim("get_app_container", device, BUNDLE_ID, "data"))
                 / "Library/Application Support/SeaReader")
        books = json.loads((shelf / "library.json").read_text())["books"]
        expected = {path.read_bytes() for path in samples}
        if len(books) != 3 or {(shelf / book["filename"]).read_bytes() for book in books} != expected:
            raise RuntimeError(f"{label} did not retain exactly three byte-identical books")
        print(f"{label} retained three unique mixed-share originals with matching bytes", flush=True)
        return
    if shared_exchange:
        fallback_book = mode == "shared-exchange-fallback"
        marker = "APPLE_READING_DATA_ALTERNATE_BOOK_REPRESENTATION_PASS" if fallback_book else "APPLE_READING_DATA_SYSTEM_SHARE_PASS"
        if marker not in output:
            raise RuntimeError(f"{label} did not complete the native share-and-merge flow")
        container = Path(sim("get_app_container", device, BUNDLE_ID, "data"))
        if mode in ("shared-exchange-invalid", "shared-exchange-oversized"):
            marker = "MALFORMED" if mode == "shared-exchange-invalid" else "OVERSIZED"
            if f"APPLE_READING_DATA_{marker}_SHARE_REJECTED" not in output:
                raise RuntimeError(f"{label} did not reject the {marker.lower()} share")
        shelf = container / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        sample, = samples
        if (shelf / book["filename"]).read_bytes() != sample.read_bytes():
            raise RuntimeError(f"{label} did not preserve the original book")
        if fallback_book:
            if not (documents / "QA-Alternate-Requested.txt").is_file():
                raise RuntimeError(f"{label} did not request the alternate EPUB representation")
            print(f"{label} opened the alternate EPUB representation and preserved its SHA-256", flush=True)
            return
        anchor = book.get("sourcePosition") or {}
        marks = book.get("marks") or []
        # The exported context maps to its UTF-16 offset in the Apple reader's chapter.
        expected_chapter = 0 if mode == "shared-exchange" else 1
        if (anchor.get("chapter") != expected_chapter or any(mark.get("noteOnly") for mark in marks)
                or [(mark["chapter"], mark["offset"]) for mark in marks] != [HARBOR_CLOSING_ANCHOR]):
            raise RuntimeError(f"{label} did not retain the expected EPUB anchor and bookmark: {anchor}, {marks}")
        if mode == "shared-exchange" and "APPLE_READING_DATA_REPEAT_SHARE_RETAINED_LOCAL_POSITION" not in output:
            raise RuntimeError(f"{label} did not verify the local position after repeating the system share")
        print(f"{label} retained EPUB chapter {expected_chapter + 1} and one shared bookmark", flush=True)
        preferences = container / "Library/Preferences" / f"{BUNDLE_ID}.plist"
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            if preferences.is_file() and plistlib.loads(preferences.read_bytes()).get("readerEPUBDefaultLayout") == "连续滚动":
                print(f"{label} persisted the shared Windows v1 EPUB layout", flush=True)
                return
            time.sleep(0.25)
        raise RuntimeError(f"{label} did not persist the shared EPUB layout")
    if mode == "large-txt-import":
        results = re.findall(r"^APPLE_MULTILINGUAL_LARGE_TXT_PASS (\S+) pages=(\d+) cold-restored=(\d+)$",
                             output, re.MULTILINE)
        if sorted(name for name, _, _ in results) != sorted(sample.name for sample in samples) or any(
            count != restored for _, count, restored in results
        ):
            raise RuntimeError(f"{label} did not verify both large TXT samples and cold reopen")
        timings = re.findall(r"^APPLE_MULTILINGUAL_LARGE_TXT_TIMING (\S+) painted-body=\d+ms "
                             r"stable-folio=\d+ms ink-samples=\d+$", output, re.MULTILINE)
        if sorted(timings) != sorted(sample.name for sample in samples):
            raise RuntimeError(f"{label} did not report visible body pixels and stable folios")
        return
    if mode == "big5":
        if not re.search(r"^APPLE_MULTILINGUAL_BIG5_PASS folio=.+$", output, re.MULTILINE):
            raise RuntimeError(f"{label} did not pass Big5 cold reopen")
        short = re.findall(r"^APPLE_MULTILINGUAL_SHORT_ENCODING_PASS (\S+)$", output, re.MULTILINE)
        if sorted(short) != ["short-big5.txt", "short-gb18030.txt"]:
            raise RuntimeError(f"{label} did not render both short encoding samples")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        digest = hashlib.sha256(samples[0].read_bytes()).hexdigest()
        book, = [row for row in json.loads((shelf / "library.json").read_text())["books"] if row["id"] == digest]
        if book.get("textEncodingOverride") != "big5" or not book.get("sourcePosition"):
            raise RuntimeError(f"{label} did not retain the selected Big5 encoding and source anchor")
        print(f"{label} persisted big5 and source anchor {book['sourcePosition']}", flush=True)
        if "APPLE_MULTILINGUAL_HKSCS_PASS hong-kong-hkscs.txt" not in output:
            raise RuntimeError(f"{label} did not restore the HKSCS sample")
        hkscs_id = hashlib.sha256(next(sample for sample in samples if sample.stem == "hong-kong-hkscs").read_bytes()).hexdigest()
        hkscs, = [row for row in json.loads((shelf / "library.json").read_text())["books"] if row["id"] == hkscs_id]
        if hkscs.get("textEncodingOverride") != "big5HKSCS":
            raise RuntimeError(f"{label} did not persist the HKSCS override")
        for stem, encoding in (("korean-euc-kr", "eucKR"), ("arabic-windows-1256", "windows1256")):
            if f"APPLE_MULTILINGUAL_LEGACY_ENCODING_PASS {stem}.txt" not in output:
                raise RuntimeError(f"{label} did not restore {stem}")
            sample = next(sample for sample in samples if sample.stem == stem)
            sample_id = hashlib.sha256(sample.read_bytes()).hexdigest()
            book, = [row for row in json.loads((shelf / "library.json").read_text())["books"] if row["id"] == sample_id]
            if book.get("textEncodingOverride") != encoding:
                raise RuntimeError(f"{label} did not persist the {encoding} override")
        return
    if mode == "reading-display":
        if "APPLE_MULTILINGUAL_READING_DISPLAY_PASS" not in output:
            raise RuntimeError(f"{label} did not verify the persisted reading display setting")
        return
    if mode == "system-split":
        passed = re.findall(r"^APPLE_MULTILINGUAL_SPLIT_PASS (\S+) width=\d+/\d+/\d+$", output, re.MULTILINE)
        expected = sorted(sample.name for sample in samples)
        if sorted(passed) != expected:
            raise RuntimeError(f"{label} did not preserve all chapter anchors during system Split View")
        docked = re.findall(r"^APPLE_MULTILINGUAL_DOCKED_SPLIT_PASS (\S+)$", output, re.MULTILINE)
        if sorted(docked) != expected:
            raise RuntimeError(f"{label} did not restore the selected docked directory for every split sample")
        return
    if mode in ("stored-epub-flow", "epub-default", "epub-exchange", "epub-export", "epub-roundtrip", "txt-default"):
        if "APPLE_MULTILINGUAL_STORED_EPUB_FLOW_PASS" not in output:
            raise RuntimeError(f"{label} did not verify the native EPUB reading flow")
        shelf = Path(sim("get_app_container", device, BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if mode == "epub-exchange" and "APPLE_EPUB_CONFLICT_CANCELLED" not in output:
            raise RuntimeError(f"{label} did not verify conflict cancellation")
        if mode == "epub-exchange":
            marks = book.get("marks", [])
            if ("APPLE_EPUB_CONFLICT_MERGED_TWICE" not in output or len(marks) != 1
                    or marks[0].get("noteOnly") or marks[0].get("note") != "First harbor note"
                    or (marks[0].get("chapter"), marks[0].get("offset")) != HARBOR_CLOSING_ANCHOR):
                raise RuntimeError(f"{label} did not retain the first EPUB note and its bookmark: {marks}")
            print(f"{label} retained the first EPUB note and one bookmark across restart and repeat merge", flush=True)
        if mode == "epub-roundtrip" and "APPLE_MULTILINGUAL_EXPORTED_EPUB_DEFAULT_REIMPORTED" not in output:
            raise RuntimeError(f"{label} did not reimport the JSON written by SeaReader")
        if mode in ("epub-exchange", "epub-export", "epub-roundtrip"):
            exported = json.loads((documents / "SeaReader-reading-data.json").read_text(encoding="utf-8"))
            if mode == "epub-exchange" and any(
                    item.get("note") in ("First harbor note", "Other harbor note") for item in exported["annotations"]):
                raise RuntimeError(f"{label} exported cancelled notes")
            if (exported.get("schema"), exported.get("version"),
                    exported.get("preferences", {}).get("epub-reading-mode")) != ("seareader.windows.reading-data", 1, "scroll"):
                raise RuntimeError(f"{label} did not export the continuous EPUB default as Windows v1")
            print(f"{label} exported Windows v1 EPUB default scroll through the system file picker", flush=True)
        if epub_exchange_input is not None:
            original = epub_exchange_input.read_bytes()
            if (documents / "QA-EPUB-Scroll.json").read_bytes() != original:
                raise RuntimeError(f"{label} did not import the unmodified Android system export")
            incoming = json.loads(original)
            for section in ("nativeEpubPositions", "bookmarks"):
                before, = incoming[section]
                after, = exported[section]
                before_anchor = json.loads(before["position"].removeprefix("native-epub:"))
                after_anchor = json.loads(after["position"].removeprefix("native-epub:"))
                if before["bookId"] != after["bookId"] or before_anchor["chapter"] != after_anchor["chapter"]:
                    raise RuntimeError(f"{label} changed the Android EPUB book or chapter in {section}")
                if section == "bookmarks" and any(
                    "English closing marker." not in anchor.get("context", "")
                    for anchor in (before_anchor, after_anchor)
                ):
                    raise RuntimeError(f"{label} changed the Android EPUB bookmark context")
            print(f"{label} preserved Android EPUB reading and bookmark chapters on system re-export", flush=True)
        if mode != "txt-default" and book.get("epubReadingLayout") != "单页":
            raise RuntimeError(f"{label} did not persist the single-page choice for this book")
        return
    if mode == "system-theme":
        passes = re.findall(r"^APPLE_MULTILINGUAL_SYSTEM_THEME_PASS (\S+) (\S+) pixels=\d+$", output, re.MULTILINE)
        phases = ("light", "dark", "sepia", "sepia-in-light", "follow-restored")
        expected = [(sample.name, phase) for sample in samples for phase in phases]
        if sorted(passes) != sorted(expected):
            raise RuntimeError(f"{label} did not verify all system appearance and independent paper transitions")
        return
    if mode == "appearance":
        samples_and_themes = re.findall(r"^APPLE_MULTILINGUAL_APPEARANCE_PASS (\S+) (\S+) pixels=\d+$", output, re.MULTILINE)
        expected = [(sample.name, theme) for sample in samples for theme in ("暖纸书房", "清透浅色", "墨色夜读")]
        if sorted(samples_and_themes) != sorted(expected):
            raise RuntimeError(f"{label} did not verify all three persisted appearances")
        navigation = re.findall(r"^APPLE_MULTILINGUAL_NAVIGATION_INK_PASS enabled=\d+ disabled=\d+$", output, re.MULTILINE)
        if len(navigation) != len(expected):
            raise RuntimeError(f"{label} did not verify the previous and next controls on each opening page")
        return
    if mode in ("directory", "direction", "study-cards", "search", "progress-scrubber"):
        marker = mode.upper().replace("-", "_")
        result = re.findall(rf"^APPLE_MULTILINGUAL_{marker}_PASS (\S+)", output, re.MULTILINE)
        expected = sorted(sample.name for sample in samples)
        if sorted(result) != expected:
            raise RuntimeError(f"{label} did not pass the {mode} checks")
        if mode == "study-cards" and re.findall(
                r"^APPLE_MULTILINGUAL_GLOSSARY_BROWSE_PASS (\S+)$", output, re.MULTILINE) != ["vertical", "fixed"]:
            raise RuntimeError(f"{label} did not filter and locate both authored glossaries")
        if mode == "study-cards" and label.startswith("iPad") and re.findall(
                r"^APPLE_MULTILINGUAL_GLOSSARY_KEY_PASS (\S+)$", output, re.MULTILINE) != ["vertical", "fixed"]:
            raise RuntimeError(f"{label} did not open, dismiss and reopen both glossaries by keyboard")
        if mode == "study-cards" and label.startswith("iPad") and re.findall(
                r"^APPLE_MULTILINGUAL_GLOSSARY_COLD_KEY_PASS (\S+)$", output, re.MULTILINE) != ["vertical", "fixed"]:
            raise RuntimeError(f"{label} did not distinguish Command-L from L after both cold launches")
        if mode == "search":
            rotated = re.findall(r"^APPLE_MULTILINGUAL_SEARCH_ROTATION_PASS (\S+)", output, re.MULTILINE)
            if sorted(rotated) != expected:
                raise RuntimeError(f"{label} did not verify original text and return across rotation")
            marks = re.findall(r"^APPLE_MULTILINGUAL_SEARCH_MARK_PASS (\S+) pixels=\d+/\d+/\d+/\d+$", output, re.MULTILINE)
            if sorted(marks) != expected:
                raise RuntimeError(f"{label} did not verify rendered search marks")
            digits = re.findall(r"^APPLE_MULTILINGUAL_PAGE_DIGITS_PASS (\S+)", output, re.MULTILINE)
            if sorted(digits) != ["ar-rtl.epub", "ar-rtl.txt"]:
                raise RuntimeError(f"{label} did not verify Arabic and Persian page digits")
        if mode == "direction":
            selection = re.findall(r"^APPLE_MULTILINGUAL_SELECTION_EDGE_PASS (\S+)", output, re.MULTILINE)
            if sorted(selection) != expected:
                raise RuntimeError(f"{label} did not pass the selection and page edge checks")
            first_chapters = re.findall(r"^APPLE_MULTILINGUAL_MIXED_FIRST_CHAPTER_PASS (\S+)", output, re.MULTILINE)
            if sorted(first_chapters) != ["ja-mixed-default", "ja-mixed-vertical-first"]:
                raise RuntimeError(f"{label} did not verify both opening chapter directions")
            swipes = re.findall(r"^APPLE_MULTILINGUAL_MIXED_SWIPE_PASS (\S+)", output, re.MULTILINE)
            if sorted(swipes) != ["ja-mixed-default.epub", "ja-mixed-vertical-first.epub"]:
                raise RuntimeError(f"{label} did not verify both mixed chapter swipe directions")
        return
    passes = re.findall(r"^APPLE_MULTILINGUAL_PASS (\S+)", output, re.MULTILINE)
    if mode != "highlights":
        expected = sorted(sample.name for sample in samples)
        chapters = re.findall(r"^APPLE_MULTILINGUAL_CHAPTER_PASS (\S+)", output, re.MULTILINE)
        if sorted(passes) != expected or sorted(chapters) != expected:
            raise RuntimeError(f"{label} did not report one reading and chapter navigation pass per sample")
    if mode == "reading":
        print(f"{label} passed {len(passes)} reading sessions", flush=True)
        return
    if mode == "large-text":
        print(f"{label} passed {len(passes)} reading sessions at maximum accessibility text size", flush=True)
        return
    highlights = re.findall(r"^APPLE_MULTILINGUAL_HIGHLIGHT_PASS (\S+)", output, re.MULTILINE)
    if sorted(highlights) != ["EPUB", "TXT"]:
        raise RuntimeError(f"{label} did not pass both localized highlighting scenarios")
    print(f"{label} passed both highlighting scenarios" if mode == "highlights" else
          f"{label} passed {len(passes)} reading sessions and both highlighting scenarios", flush=True)


@contextmanager
def booted_simulator(name, device_type, runtime):
    device = str(uuid.UUID(sim("create", name, f"com.apple.CoreSimulator.SimDeviceType.{device_type}", runtime))).upper()

    def interrupt(signum, _frame):
        raise SystemExit(128 + signum)

    handlers = {signum: signal.signal(signum, interrupt) for signum in (signal.SIGTERM, signal.SIGHUP)}
    try:
        for attempt in range(2):
            sim("boot", device)
            try:
                subprocess.run(["xcrun", "simctl", "bootstatus", device, "-b"], check=True,
                               stdout=subprocess.PIPE, timeout=300)
                break
            except subprocess.TimeoutExpired as error:
                if attempt:
                    raise RuntimeError(f"Simulator {device} did not finish startup after restart") from error
                print(f"Simulator {device} startup timed out; restarting this test device", flush=True)
                sim("shutdown", device)
        yield device
    finally:
        try:
            subprocess.run(["xcrun", "simctl", "shutdown", device], check=False, capture_output=True)
            sim("delete", device)
            # CoreSimulator keeps these host logs even after removing the device.
            logs = Path.home() / "Library" / "Logs" / "CoreSimulator" / device
            with suppress(FileNotFoundError):
                shutil.rmtree(logs)
        finally:
            for signum, handler in handlers.items():
                signal.signal(signum, handler)


def verify_runtime(runtime, selection, app, test_plan, samples, work, mode, previous=None, *, shelf_evidence=None,
                   maximum_text_size=False, epub_exchange_input=None, reader_evidence=None):
    print(f"Testing {runtime}", flush=True)
    for key in selection:
        label, device_type = DEVICES[key]
        prefix = f"{key}-{runtime.split('.')[-1].lower()}"
        plan = test_plan
        if reader_evidence is not None:
            directory = reader_evidence / prefix
            directory.mkdir(parents=True)
            plan = test_plan_with_environment(test_plan, prefix, {"SEAREADER_READER_SCREENSHOTS": str(directory.resolve())})
        with booted_simulator(f"SeaReader Multilingual QA {label}", device_type, runtime) as device:
            verify_device(device, label, app, plan, samples, work, mode, previous,
                          shelf_evidence=shelf_evidence, evidence_prefix=prefix, maximum_text_size=maximum_text_size,
                          epub_exchange_input=epub_exchange_input)
        if reader_evidence is not None:
            expected = {f"{sample.name}-{phase}.png" for sample in samples for phase in ("opening", "restored")}
            if {path.name for path in directory.glob("*.png")} != expected:
                raise RuntimeError(f"Incomplete reader screenshots for {prefix}")


def build_for_testing(ios, work, name, *, simulator_signing=False):
    subprocess.run(["xcodegen", "generate"], cwd=ios, check=True)
    build = work / f"{name}-build"
    print(f"Building {name} SeaReader and the Release UI test runner", flush=True)
    signing = ["CODE_SIGNING_ALLOWED=YES", "CODE_SIGN_IDENTITY=-"] if simulator_signing else ["CODE_SIGNING_ALLOWED=NO"]
    recorded_run(["xcodebuild", "-scheme", SCHEME, "-configuration", "Release",
                  "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", str(build),
                  f"ARCHS={platform.machine()}", *signing, "build-for-testing"],
                 work / f"{name}-build.log", cwd=ios)
    products = build / "Build/Products"
    test_plan, = products.glob("*.xctestrun")
    app = products / "Release-iphonesimulator/SeaReader.app"
    return app, test_plan


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", *DEVICES), default="both")
    parser.add_argument("--runtime", action="append", help="Simulator runtime ID. Repeat to test multiple runtimes.")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--page-roundtrip-only", dest="mode", action="store_const", const="page-roundtrip",
                       help="Verify all twelve books page by page on the way to the end and back")
    modes.add_argument("--reading-only", dest="mode", action="store_const", const="reading",
                       help="Check all twelve books, page turns, chapter navigation and cold reopen")
    for mode in ("highlights", "large-bookmark", "directory", "big5", "direction", "study-cards", "large-text", "large-txt-import", "search", "appearance", "system-theme", "stored-epub-flow", "epub-default", "epub-exchange", "epub-export", "epub-roundtrip", "shared-exchange", "shared-exchange-cold", "shared-exchange-invalid", "shared-exchange-oversized", "txt-default", "reading-display", "hardware-keyboard", "system-split", "shelf-layout", "book-details"):
        modes.add_argument(f"--{mode}-only", dest="mode", action="store_const", const=mode)
    modes.add_argument("--home-actions-only", dest="mode", action="store_const", const="home-actions",
                       help="Import from Home via Files, search, open, return and change library appearance")
    modes.add_argument("--import-visibility-only", dest="mode", action="store_const", const="import-visibility",
                       help="Check active filters after cancellation, a damaged file and a mixed duplicate import")
    modes.add_argument("--files-import-only", dest="mode", action="store_const", const="files-import",
                       help="Import the 12 samples as a batch through the native Files picker")
    modes.add_argument("--progress-scrubber-only", dest="mode", action="store_const", const="progress-scrubber",
                       help="Try the native page slider, cancel or jump, and return to the original page")
    modes.add_argument("--manage-shelf-only", dest="mode", action="store_const", const="manage-shelf",
                       help="Create, rename and retry deletion of the active shelf without losing books")
    modes.add_argument("--batch-shelf-only", dest="mode", action="store_const", const="batch-shelf",
                       help="Organize multiple books directly from the native shelf")
    modes.add_argument("--directory-scroll-only", dest="mode", action="store_const", const="directory-scroll",
                       help="Verify chapter selection and scroll context in the native reading directory")
    modes.add_argument("--reader-find-continuity-only", dest="mode", action="store_const", const="reader-find-continuity",
                       help="Restore the selected native search result and both reader back anchors")
    modes.add_argument("--selection-find-only", dest="mode", action="store_const", const="selection-find",
                       help="Find literal native TXT, horizontal EPUB, vertical EPUB, and PDF selections and return")
    modes.add_argument("--selection-copy-only", dest="mode", action="store_const", const="selection-copy",
                       help="Check native selection copies and saved excerpts for TXT, reflowable and fixed EPUB, and PDF")
    modes.add_argument("--rich-footnote-only", dest="mode", action="store_const", const="rich-footnote",
                       help="Verify the shared EPUB footnote through horizontal, vertical, and fixed reader links")
    modes.add_argument("--fixed-epub-note-only", dest="mode", action="store_const", const="fixed-epub-note",
                       help="Save and reopen a native fixed EPUB text selection and verify its original archive and link")
    modes.add_argument("--fixed-epub-selection-only", dest="mode", action="store_const", const="fixed-epub-selection",
                       help="Copy with source and verify individual XHTML and SVG search occurrences")
    modes.add_argument("--vertical-finish-only", dest="mode", action="store_const", const="vertical-finish",
                       help="Check final columns, explicit completion and reread history for both writing directions")
    modes.add_argument("--vertical-find-rotation-only", dest="mode", action="store_const", const="vertical-find-rotation",
                       help="Rotate both vertical EPUB directions and verify adjacent Find hits, clearing and return")
    modes.add_argument("--epub-find-step-only", dest="mode", action="store_const", const="epub-find-step",
                       help="Move to adjacent fixed and reflow EPUB matches from the native reader")
    modes.add_argument("--pdf-find-step-only", dest="mode", action="store_const", const="pdf-find-step",
                       help="Step through PDF text matches across native result batches and restore reader history")
    modes.add_argument("--chapter-reading-order-only", dest="mode", action="store_const", const="chapter-reading-order",
                       help="Check numbered EPUB lines across a short middle chapter in paged and continuous layouts")
    modes.add_argument("--bookmark-previews-only", dest="mode", action="store_const", const="bookmark-previews",
                       help="Distinguish, search, edit and reopen same-page TXT and EPUB bookmarks after reflow")
    modes.add_argument("--continuous-source-sync-only", dest="mode", action="store_const", const="continuous-source-sync",
                       help="Verify continuous TXT and EPUB source anchors after remote restore, scrolling and cold launch")
    modes.add_argument("--epub-printed-find-only", dest="mode", action="store_const", const="epub-printed-find",
                       help="Find original EPUB page labels alongside page shortcuts and literal text matches")
    modes.add_argument("--fixed-epub-preview-search-only", dest="mode", action="store_const", const="fixed-epub-preview-search",
                       help="Download fixed EPUB and recover original search paint and Return through cold preview")
    modes.add_argument("--fixed-svg-note-only", dest="mode", action="store_const", const="fixed-svg-note",
                       help="Save and reopen a native standalone SVG spine selection and verify its authored link")
    modes.add_argument("--fixed-svg-accessibility-only", dest="mode", action="store_const", const="fixed-svg-accessibility",
                       help="Verify system accessibility for standalone SVG text, authored links, and note editing")
    modes.add_argument("--fixed-epub-geometry-note-only", dest="mode", action="store_const", const="fixed-epub-geometry-note",
                       help="Round-trip Windows fixed EPUB page regions through the native reader and Files")
    modes.add_argument("--fixed-epub-geometry-roundtrip-only", dest="mode", action="store_const",
                       const="fixed-epub-geometry-roundtrip",
                       help="Export and restore fixed EPUB reading data through Files on a fresh shelf")
    modes.add_argument("--annual-goals-only", dest="mode", action="store_const", const="annual-goals",
                       help="Expand seven finished books, correct the year and verify the capped annual progress")
    modes.add_argument("--reading-goals-only", dest="mode", action="store_const", const="reading-goals",
                       help="Check seven days, streaks, steppers and manual daily and annual goal entry across relaunch")
    modes.add_argument("--cloud-account-only", dest="mode", action="store_const", const="cloud-account",
                       help="Open the native WorkOS account entry without a real account")
    modes.add_argument("--cloud-browser-only", dest="mode", action="store_const", const="cloud-browser",
                       help="Open, reopen and cancel the hosted WorkOS sign-in in Safari")
    modes.add_argument("--pdf-selection-note-only", dest="mode", action="store_const", const="pdf-selection-note",
                       help="Create a note directly from a PDFKit selection, retry, and reopen the saved anchor")
    modes.add_argument("--shelf-drop-only", dest="mode", action="store_const", const="shelf-drop",
                       help="Drag typed book attachments into the native shelf from disposable sources")
    modes.add_argument("--reread-restart-only", dest="mode", action="store_const", const="reread-restart",
                       help="Restart one active reread from the reader and the shelf, then cancel after cold launch")
    modes.add_argument("--home-resume-only", dest="mode", action="store_const", const="home-resume",
                       help="Verify the resume carousel, format and progress in the full list and same-title books")
    modes.add_argument("--shelf-arrival-expiry-only", dest="mode", action="store_const", const="shelf-arrival-expiry",
                       help="Verify new-book pinning and automatic 24-hour expiry through two cold launches")
    modes.add_argument("--series-overview-only", dest="mode", action="store_const", const="series-overview",
                       help="Open book details, choose a volume and restore the filtered series after cold launch")
    modes.add_argument("--selection-note-retry-only", dest="mode", action="store_const", const="selection-note-retry",
                       help="Retry a selection-note edit after an actual library index write failure")
    modes.add_argument("--direct-selection-note-only", dest="mode", action="store_const", const="direct-selection-note",
                       help="Create notes directly from native TXT, horizontal EPUB, and vertical EPUB selections")
    modes.add_argument("--authored-vertical-note-only", dest="mode", action="store_const", const="authored-vertical-note",
                       help="Open notes and authored links in a continuous vertical EPUB and verify the cold source")
    modes.add_argument("--mixed-files-share-only", dest="mode", action="store_const", const="shared-exchange-mixed",
                       help="Verify five multilingual attachments plus an unavailable file through the system share sheet")
    modes.add_argument("--shared-exchange-fallback-only", dest="mode", action="store_const", const="shared-exchange-fallback",
                       help="Open a book from an alternate file representation in the system share panel")
    modes.add_argument("--replace-from-ref", help="Build an older Git commit and verify an in-place update")
    modes.add_argument("--txt-title-upgrade-from-ref",
                       help="Verify English and Arabic TXT 38-to-37 page reflow on iPhone SE at maximum text size")
    parser.add_argument("--upgrade-all-languages", action="store_true",
                        help="Verify that all six fixed multilingual samples are upgraded when replacing from a reference build")
    parser.add_argument("--reader-evidence-dir", type=Path,
                        help="Capture opening and cold-restored pages under SEAREADER_SCRATCH")
    parser.add_argument("--shelf-evidence-dir", type=Path, help="Write native bookshelf screenshots to a new directory")
    parser.add_argument("--epub-exchange-input", type=Path,
                        help="Import and re-export the Android system EPUB data from the same scratch run")
    parser.add_argument("--maximum-text-size", action="store_true",
                        help="Use maximum system text size for split-screen, page slider, reading direction, rich footnote, or native and hosted sign-in checks")
    args = parser.parse_args()
    if args.txt_title_upgrade_from_ref:
        if args.device != "iphone-se" or args.upgrade_all_languages:
            parser.error("--txt-title-upgrade-from-ref requires --device iphone-se and its two TXT fixtures")
        args.replace_from_ref = args.txt_title_upgrade_from_ref
        args.mode = "txt-title-upgrade"
    if args.upgrade_all_languages and not args.replace_from_ref:
        parser.error("--upgrade-all-languages requires --replace-from-ref")
    if args.epub_exchange_input is not None and args.mode != "epub-exchange":
        parser.error("--epub-exchange-input requires --epub-exchange-only")
    if args.maximum_text_size and args.mode not in ("system-split", "progress-scrubber", "direction", "rich-footnote", "cloud-account", "cloud-browser"):
        parser.error("--maximum-text-size requires --system-split-only, --progress-scrubber-only, --direction-only, --rich-footnote-only, --cloud-account-only, or --cloud-browser-only")
    if args.reader_evidence_dir is not None:
        if args.mode not in ("reading", "large-text"):
            parser.error("--reader-evidence-dir requires --reading-only or --large-text-only")
        root = args.reader_evidence_dir.resolve()
        if root.exists() or not root.is_relative_to(Path(os.environ["SEAREADER_SCRATCH"]).resolve()):
            parser.error("--reader-evidence-dir must be a new directory in SEAREADER_SCRATCH")
    if args.shelf_evidence_dir is not None and args.mode != "shelf-layout":
        parser.error("--shelf-evidence-dir requires --shelf-layout-only")
    if args.shelf_evidence_dir is not None and args.shelf_evidence_dir.exists():
        parser.error("--shelf-evidence-dir must be a new directory")
    selection = ("iphone", "ipad") if args.device == "both" else [args.device]
    if args.mode in ("system-split", "hardware-keyboard"):
        if args.device not in ("both", "ipad"):
            parser.error(f"--{args.mode}-only requires an iPad")
        selection = ["ipad"]
    runtimes = args.runtime or ["com.apple.CoreSimulator.SimRuntime.iOS-18-1"]

    with tempfile.TemporaryDirectory(prefix="seareader-apple-multilingual-") as directory:
        work = Path(directory).resolve()
        variants = args.mode in ("direction", "vertical-find-rotation")
        ios, fixtures = prepare_project(work, direction_variants=variants)
        samples = sorted(path for path in fixtures.iterdir() if path.suffix in (".txt", ".epub"))
        if len(samples) != (16 if variants else 12):
            raise RuntimeError("Unexpected number of multilingual sample files")
        if args.mode == "txt-title-upgrade":
            samples = [fixtures / name for name in ("en.txt", "ar-rtl.txt")]
        elif args.replace_from_ref and not args.upgrade_all_languages:
            samples = [fixtures / name for name in ("zh-hant-big5.txt", "ja-vertical.epub", "ar-rtl.txt")]
        if args.upgrade_all_languages:
            expected = {f"{language}.{extension}" for language in ("zh-hans", "en", "ko", "zh-hant-big5", "ja-vertical", "ar-rtl") for extension in ("txt", "epub")}
            if {path.name for path in samples} != expected:
                raise RuntimeError("Unexpected multilingual sample file names for --upgrade-all-languages")
        if args.mode in ("appearance", "system-theme"):
            samples = [fixtures / name for name in ("ja-vertical.epub", "ar-rtl.txt")]
        if args.mode in ("system-split", "progress-scrubber"):
            samples = [fixtures / name for name in ("ja-vertical.epub", "ar-rtl.txt", "ar-rtl.epub", "zh-hant-big5.txt")]
        mixed_share = []
        if args.mode == "shared-exchange-mixed":
            from zipfile import ZipFile
            from FormatFeed.multilingual_fixtures import write_device_archive

            archive = work / "mixed-share.zip"
            write_device_archive(archive, mixed_share=True)
            with ZipFile(archive) as books:
                mixed_share = [Path(books.extract(name, work)) for name in books.namelist()
                               if name.startswith("mixed-share/")]
            samples = [path for path in mixed_share if path.name not in ("renamed-big5.txt", "truncated.epub")]
        elif args.mode and args.mode.startswith("shared-exchange"):
            samples = [ROOT / "native/tests/FormatFeed/epub-exchange/en.epub"]
        elif args.mode in ("stored-epub-flow", "epub-default", "epub-exchange", "epub-export", "epub-roundtrip",
                           "reading-display", "hardware-keyboard"):
            samples = [fixtures / "en.epub"]
        if args.mode == "epub-exchange":
            samples = [ROOT / "native/tests/FormatFeed/epub-exchange/en.epub"]
        if args.epub_exchange_input is not None:
            original, = json.loads(args.epub_exchange_input.read_bytes())["books"]
            if hashlib.sha256(samples[0].read_bytes()).hexdigest() != original["id"]:
                parser.error("--epub-exchange-input does not match the shared original EPUB")
        if args.mode in ("txt-default", "book-details"):
            samples = [fixtures / "en.txt"]
        if args.mode in ("batch-shelf", "manage-shelf"):
            samples = [fixtures / name for name in ("en.txt", "ko.txt", "zh-hans.txt")]
        if args.mode == "directory-scroll":
            samples = [directory_scroll_fixture(fixtures)]
        if args.mode == "reader-find-continuity":
            samples = [reader_find_fixture(fixtures)]
        if args.mode == "pdf-find-step":
            samples = [pdf_find_step_fixture(fixtures)]
        if args.mode == "selection-find":
            samples = selection_find_fixtures(fixtures)
        if args.mode in ("selection-copy", "pdf-selection-note"):
            samples = selection_copy_fixtures(fixtures, include_fixed=args.mode == "selection-copy")
            if args.mode == "pdf-selection-note":
                pdf = samples[-1]
                samples = [pdf, pdf_note_fallback_fixture(pdf.parent)]
        if args.mode == "shelf-drop":
            samples = prepare_shelf_drop_sources(ios)
        if args.mode == "shelf-arrival-expiry":
            samples = [fixtures / "en.txt", fixtures / "ko.txt"]
        if args.mode in ("home-resume", "reread-restart"):
            samples = home_resume_fixtures(fixtures)
            if args.mode == "reread-restart":
                samples = samples[:1]
        if args.mode == "series-overview":
            samples = [fixtures / "en.epub"]
        if args.mode == "selection-note-retry":
            samples = [fixtures / "en.txt", fixtures / "en.epub"]
        if args.mode in ("direct-selection-note", "annual-goals"):
            samples = [fixtures / name for name in ("en.txt", "en.epub", "ja-vertical.epub", "zh-hant-big5.txt", "ar-rtl.txt", "zh-hans.txt", "ko.txt")]
        if args.mode == "authored-vertical-note":
            samples = [authored_vertical_note_fixture(fixtures)]
        if args.mode == "search":
            samples = [fixtures / name for name in ("ja-vertical.epub", "ar-rtl.txt", "ar-rtl.epub")]
        if args.mode == "large-txt-import":
            samples = []
            for layout in ("multiline", "single-line"):
                source = fixtures / f"large-txt-{layout}.txt"
                separator = "\n" if layout == "multiline" else " "
                unit = ("Harbor lanterns guide the ferry throughout the night." + separator).encode()
                with source.open("wb") as book:
                    book.write(("潮來潮往 " + separator).encode())
                    book.write(unit * (14 * 1024 * 1024 // len(unit)))
                    book.write("終".encode())
                samples.append(source)
        if args.mode == "large-bookmark":
            samples = [fixtures / "en.txt"]
        if args.mode == "highlights":
            samples = [sample for sample in samples if sample.stem == "en"]
        if args.mode == "big5":
            samples = [fixtures / "zh-hant-big5.txt"]
            for encoding, text in (("big5", "臺灣圖書館舊藏書目。"), ("gb18030", "台湾图书馆旧藏书目。")):
                sample = fixtures / f"short-{encoding}.txt"
                sample.write_bytes(text.encode(encoding))
                samples.append(sample)
            hong_kong = fixtures / "hong-kong-hkscs.txt"
            hong_kong.write_bytes("香港𨋢內可見邨字。".encode("big5hkscs"))
            samples.append(hong_kong)
            for name, encoding, text in (
                ("korean-euc-kr", "euc_kr", "항구의 오래된 도서관."),
                ("arabic-windows-1256", "cp1256", "خاتمة سجل الميناء SeaReader B12."),
            ):
                sample = fixtures / f"{name}.txt"
                sample.write_bytes(text.encode(encoding))
                samples.append(sample)
        if args.mode == "vertical-finish":
            samples = vertical_finish_fixtures(fixtures)
        if args.mode == "vertical-find-rotation":
            samples = vertical_find_fixtures(fixtures)
        if args.mode == "direction":
            samples = [fixtures / name for name in ("ja-mixed-default.epub", "ja-mixed-vertical-first.epub", "ja-vertical.epub", "ja-vertical-lr-ltr.epub",
                                                     "ja-vertical-rl-ltr.epub", "ar-rtl.epub", "en.txt")]
        if args.mode == "study-cards":
            generator = ROOT / "native/tests/FormatFeed/mobile_fixtures.py"
            subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(work / "native")],
                           check=True)
            samples = [ios / "Tests/Fixtures" / f"mobile-epub-glossary-{layout}.epub"
                       for layout in ("vertical", "fixed")]
        if args.mode in FIXED_GEOMETRY_MODES:
            samples = [fixed_epub_geometry_fixture(work, ios, fixtures)]
        if args.mode == "fixed-epub-selection":
            samples = fixed_epub_selection_fixtures(fixtures, preview_link=True)
        if args.mode == "fixed-epub-preview-search":
            _, svg = fixed_epub_selection_fixtures(fixtures, preview_link=True)
            samples = [svg]
        if args.mode == "epub-find-step":
            samples = epub_find_step_fixtures(fixtures)
        if args.mode in ("continuous-source-sync", "bookmark-previews", "chapter-reading-order"):
            from FormatFeed.printed_find_fixtures import write_continuous_source_fixtures
            samples = write_continuous_source_fixtures(fixtures)
            if args.mode == "chapter-reading-order":
                samples = samples[1:]
        if args.mode == "epub-printed-find":
            from FormatFeed.printed_find_fixtures import write_printed_find_fixtures
            samples = write_printed_find_fixtures(fixtures)
        if args.mode in ("fixed-svg-note", "fixed-svg-accessibility"):
            samples = [fixed_svg_epub_fixture(fixtures)]
        if args.mode in ("rich-footnote", "fixed-epub-note"):
            generator = ROOT / "native/tests/FormatFeed/mobile_fixtures.py"
            subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(work / "native")],
                           check=True)
            manifest_path = fixtures / "manifest.json"
            manifest = json.loads(manifest_path.read_text())
            samples = []
            choices = [("mobile-rich-footnote-fixed", "Styled Footnote (Fixed)")]
            if args.mode == "rich-footnote":
                choices.insert(0, ("mobile-rich-footnote", "Styled Footnote"))
            for name, title in choices:
                sample = fixtures / (name + ".epub")
                shutil.copyfile(ios / "Tests/Fixtures" / sample.name, sample)
                manifest.append({"name": name, "title": title})
                samples.append(sample)
            manifest_path.write_text(json.dumps(manifest))
        if args.mode == "directory":
            source = fixtures / "printed-directory.txt"
            bridge = "本文をここから読む。📖\r\n" * 120
            source.write_bytes(("目次\r\nChapter 1: The Harbor\r\nChapter 2: The Lantern\r\n"
                                "Chapter 3 .... 20\r\n" + bridge + "  ## Chapter 1: The Harbor ##\r\n" +
                                bridge + "  Chapter 2: The Lantern\r\nSection IV: The Pier\r\n" +
                                "Chapter 4: https://example.invalid/\r\n  Chapter 2: The Lantern").encode())
            samples = [source]
            for name, label, first, second in (
                ("printed-ko", "목차", "제1장 새벽 안개", "제２장 돌아오는 배"),
                ("printed-ar", "جدول المحتويات", "الفصل الأول: ضباب الصباح", "الفصل الثاني: مصباح المساء"),
            ):
                source = fixtures / f"{name}.txt"
                bridge = "📖 النص هنا. 책의 본문입니다.\r\n" * 100
                source.write_bytes((f"{label}\r\n{first}\r\n{second}\r\n" + bridge +
                                    f"  ## {first} ##\r\n" + bridge + second).encode())
                samples.append(source)

        previous = None
        if args.replace_from_ref:
            previous_ios = prepare_previous_project(work, ios, args.replace_from_ref)
            # Legacy single-action editors switch from adding a bookmark to saving a note.
            legacy = 'currentMark == nil ? "添加书签" : "保存笔记"' in (
                previous_ios / "Sources/SeaReaderApp.swift"
            ).read_text()
            previous = (*build_for_testing(previous_ios, work, "previous"), "保存笔记" if legacy else "移除书签")
        shared_exchange = args.mode is not None and args.mode.startswith("shared-exchange")
        if (shared_exchange or args.mode in FIXED_GEOMETRY_MODES or
                args.mode in ("files-import", "home-actions", "epub-exchange", "epub-export", "epub-roundtrip")):
            build_exchange_fixture_provider(work, books=samples if args.mode in ("files-import", "home-actions") else (),
                                            fixed_epub=samples[0] if args.mode in FIXED_GEOMETRY_MODES else None,
                                            epub_exchange_input=args.epub_exchange_input, mixed_share=mixed_share)
        app, test_plan = build_for_testing(ios, work, "current", simulator_signing=args.mode == "cloud-browser")
        if shared_exchange:
            entitlements = ios / "Shared/AppGroup.entitlements"
            extension, = (app / "PlugIns").glob("*.appex")
            for bundle in (extension, app):
                subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements",
                                str(entitlements), str(bundle)], check=True)
        shelf_evidence = None
        if args.shelf_evidence_dir is not None:
            shelf_evidence = work / "shelf-evidence"
            shelf_evidence.mkdir()
            test_plan = test_plan_with_environment(test_plan, "shelf-evidence", {"SEAREADER_CAPTURE_SHELF": "1"})
        if args.mode == "fixed-epub-preview-search":
            with fixed_preview_feed(samples[0]) as feed:
                test_plan = test_plan_with_environment(test_plan, "fixed-preview", {"SEAREADER_FIXED_PREVIEW_RSS_URL": feed})
                for runtime in runtimes:
                    verify_runtime(runtime, selection, app, test_plan, samples, work, args.mode)
            return
        for runtime in runtimes:
            verify_runtime(runtime, selection, app, test_plan, samples, work, args.mode, previous,
                           shelf_evidence=shelf_evidence, maximum_text_size=args.maximum_text_size,
                           epub_exchange_input=args.epub_exchange_input, reader_evidence=args.reader_evidence_dir)
        if shelf_evidence is not None:
            shutil.copytree(shelf_evidence, args.shelf_evidence_dir)


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
