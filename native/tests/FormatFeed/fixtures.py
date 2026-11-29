"""Build the actual ebooks used by the local SeaReader format feed."""

from __future__ import annotations

import argparse
import base64
import hashlib
from html import escape
from http.client import HTTPException
from io import BytesIO
import json
from pathlib import Path
import struct
import tempfile
from textwrap import wrap
from urllib.request import Request, urlopen
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo
import zlib


TITLE = "Harbor Notes"
AUTHOR = "SeaReader Test Library"
PRINT_REPLICA_TITLE = "Soundings at Low Tide"
EPUB_TYPE = "application/epub+zip"
ODT_TYPE = "application/vnd.oasis.opendocument.text"
DOCX_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
FB2_TYPE = "application/x-fictionbook+xml"
XHTML_NS = "http://www.w3.org/1999/xhtml"
CHAPTERS = ("Chapter 1: The Lighthouse", "Chapter 2: The Tide Ledger")
PROSE = (
    (
        "At dawn, Mira counted the brass steps inside the lighthouse. Fog softened the shore until the bell and the gulls sounded equally far away.",
        "A note by the window asked the next keeper to leave the lamp bright until the mail boat reached the blue buoy. Mira drew a small triangle beside that instruction, then balanced the lantern on its hook.",
        "From the top landing she could see ripples pushing against the pier. She opened her pocket notebook and wrote down what had changed since yesterday.",
    ),
    (
        "Jon found the old tide ledger on a shelf beneath the dock clock. Its pages had measurements in pencil, a few ferry receipts, and drawings of boats waiting to pass.",
        "He copied only the new readings and left the old marks in place. When the last boat had crossed, he added the evening tide and compared it with the morning entry.",
        "Mira met him outside with a bundle of dry paper. Together they made a clean copy for the next keeper and left the original ledger on its shelf.",
    ),
)
LIBMOBI_REVISION = "85dcfe803fc2a21020ddcf15c3eb66b93d388add"
MAX_KINDLE_BYTES = 8 * 1024 * 1024
# The same DRM-free upstream test inputs and aliases as Test-PortablePackage.ps1.
KINDLE_FIXTURES = (
    ("kindle-cp1252.mobi", "Kindle CP1252 (MOBI)", "application/x-mobipocket-ebook", "sample-cp1252.mobi",
     "e77aa8f99d65f12bc7b5d71f272a2a4a8f36fe6d5c00e9b95c8a926b145ad088"),
    ("kindle-ncx.azw", "Kindle NCX (AZW)", "application/x-mobipocket-ebook", "sample-ncx.mobi",
     "bb33217f3369d8ca6c5a373ca8e21a151be5494f5de6623aa9e7f42fb5fed743"),
    ("kindle-kf8.azw3", "Kindle KF8 (AZW3)", "application/vnd.amazon.ebook", "sample-obfuscated-fonts.mobi",
     "34fc67043eeeaa6563481d6ea2fea1b5349cb73e459a1f10e3aa09186f56302e"),
)


def chapters(format_label: str) -> list[tuple[str, tuple[str, ...]]]:
    return [
        (heading, (f"Harbor ledger marker {format_label} {index + 1}.", *PROSE[index]))
        for index, heading in enumerate(CHAPTERS)
    ]


def archive(parts: list[tuple[str, str | bytes]], *, first_stored: bool = False) -> bytes:
    result = BytesIO()
    with ZipFile(result, "w") as package:
        for index, (name, data) in enumerate(parts):
            entry = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            entry.compress_type = ZIP_STORED if index == 0 and first_stored else ZIP_DEFLATED
            package.writestr(entry, data)
    return result.getvalue()


def text_book() -> bytes:
    blocks = [TITLE, AUTHOR, *("\n\n".join((heading, *body)) for heading, body in chapters("TXT"))]
    return ("\n\n".join(blocks) + "\n\nThe harbor lights are on. 港口灯已亮。港の灯がともりました。\n").encode()


def reading_markup(format_label: str) -> str:
    return "".join(
        f'<section id="chapter-{index}"><h1>{escape(heading)}</h1>'
        + "".join(f"<p>{escape(paragraph)}</p>" for paragraph in body) + "</section>"
        for index, (heading, body) in enumerate(chapters(format_label), 1)
    )


def xhtml_document(title: str, body: str, *, epub_nav: bool = False) -> str:
    extra = ' xmlns:epub="http://www.idpf.org/2007/ops"' if epub_nav else ""
    return (f'<?xml version="1.0" encoding="UTF-8"?><html xmlns="{XHTML_NS}"{extra} xml:lang="en">'
            f"<head><title>{escape(title)}</title></head><body>{body}</body></html>")


def html_book() -> bytes:
    return ('<!doctype html><html lang="en"><head><meta charset="utf-8">'
            f"<title>{TITLE}</title></head><body>{reading_markup('HTML')}</body></html>").encode()


def epub_book() -> bytes:
    nav_list = "".join(f'<li><a href="chapter-{index}.xhtml">{escape(heading)}</a></li>'
                       for index, heading in enumerate(CHAPTERS, 1))
    parts = [
        ("mimetype", EPUB_TYPE),
        ("META-INF/container.xml", '<?xml version="1.0" encoding="UTF-8"?>'
         '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
         '<rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'),
        ("EPUB/package.opf", '<?xml version="1.0" encoding="UTF-8"?>'
         '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id">'
         '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
         f'<dc:identifier id="book-id">urn:seareader:test:harbor-notes:epub</dc:identifier><dc:title>{TITLE}</dc:title>'
         f'<dc:creator>{AUTHOR}</dc:creator><dc:language>en</dc:language>'
         '<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta></metadata><manifest>'
         '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
         '<item id="ch1" href="chapter-1.xhtml" media-type="application/xhtml+xml"/>'
         '<item id="ch2" href="chapter-2.xhtml" media-type="application/xhtml+xml"/>'
         '</manifest><spine><itemref idref="ch1"/><itemref idref="ch2"/></spine></package>'),
        ("EPUB/nav.xhtml", xhtml_document("Contents", f'<nav epub:type="toc" id="toc"><h1>Contents</h1><ol>{nav_list}</ol></nav>',
                                        epub_nav=True)),
    ]
    for index, (heading, body) in enumerate(chapters("EPUB"), 1):
        markup = f"<h1>{escape(heading)}</h1>" + "".join(f"<p>{escape(paragraph)}</p>" for paragraph in body)
        parts.append((f"EPUB/chapter-{index}.xhtml", xhtml_document(heading, markup)))
    return archive(parts, first_stored=True)


def fb2_book(format_label: str) -> bytes:
    body = "".join(
        f'<section id="chapter-{index}"><title><p>{escape(heading)}</p></title>'
        + "".join(f"<p>{escape(paragraph)}</p>" for paragraph in text) + "</section>"
        for index, (heading, text) in enumerate(chapters(format_label), 1)
    )
    return ('<?xml version="1.0" encoding="UTF-8"?>'
            '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">'
            '<description><title-info><genre>adventure</genre><author><nickname>SeaReader Test Library</nickname></author>'
            f'<book-title>{TITLE}</book-title><lang>en</lang></title-info><document-info>'
            '<author><nickname>SeaReader Test Library</nickname></author><date>2026-01-01</date>'
            f'<id>urn:seareader:test:harbor-notes:{format_label.lower()}</id><version>1.0</version>'
            f"</document-info></description><body>{body}</body></FictionBook>").encode()


def docx_book() -> bytes:
    word = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    metadata = ('<?xml version="1.0" encoding="UTF-8"?>'
                '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
                'xmlns:dc="http://purl.org/dc/elements/1.1/">'
                f'<dc:title>{TITLE}</dc:title><dc:creator>{AUTHOR}</dc:creator></cp:coreProperties>')
    paragraphs = "".join(
        f'<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>{escape(heading)}</w:t></w:r></w:p>'
        + "".join(f"<w:p><w:r><w:t>{escape(paragraph)}</w:t></w:r></w:p>" for paragraph in body)
        for heading, body in chapters("DOCX")
    )
    relationships = "http://schemas.openxmlformats.org/package/2006/relationships"
    office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    main = "application/vnd.openxmlformats-officedocument.wordprocessingml"
    return archive([
        ("[Content_Types].xml", '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
         '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
         f'<Override PartName="/word/document.xml" ContentType="{main}.document.main+xml"/>'
         f'<Override PartName="/word/styles.xml" ContentType="{main}.styles+xml"/>'
         '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
         '</Types>'),
        ("_rels/.rels", f'<Relationships xmlns="{relationships}">'
         f'<Relationship Id="rId1" Type="{office}/officeDocument" Target="word/document.xml"/>'
         f'<Relationship Id="rId2" Type="{relationships}/metadata/core-properties" Target="docProps/core.xml"/>'
         '</Relationships>'),
        ("word/_rels/document.xml.rels", f'<Relationships xmlns="{relationships}">'
         f'<Relationship Id="rId1" Type="{office}/styles" Target="styles.xml"/></Relationships>'),
        ("docProps/core.xml", metadata),
        ("word/document.xml", f'<w:document xmlns:w="{word}"><w:body>{paragraphs}</w:body></w:document>'),
        ("word/styles.xml", f'<w:styles xmlns:w="{word}"><w:style w:type="paragraph" w:styleId="Heading1">'
         '<w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="36"/>'
         '</w:rPr></w:style></w:styles>'),
    ])


def odt_book() -> bytes:
    office = "urn:oasis:names:tc:opendocument:xmlns:office:1.0"
    text = "urn:oasis:names:tc:opendocument:xmlns:text:1.0"
    manifest = "urn:oasis:names:tc:opendocument:xmlns:manifest:1.0"
    paragraphs = "".join(
        f'<text:h text:outline-level="1">{escape(heading)}</text:h>'
        + "".join(f"<text:p>{escape(paragraph)}</text:p>" for paragraph in body)
        for heading, body in chapters("ODT")
    )
    return archive([
        ("mimetype", ODT_TYPE),
        ("content.xml", f'<office:document-content xmlns:office="{office}" xmlns:text="{text}" office:version="1.3">'
         f'<office:body><office:text>{paragraphs}</office:text></office:body></office:document-content>'),
        ("meta.xml", f'<office:document-meta xmlns:office="{office}" xmlns:dc="http://purl.org/dc/elements/1.1/" '
         f'office:version="1.3"><office:meta><dc:title>{TITLE}</dc:title><dc:creator>{AUTHOR}</dc:creator>'
         '</office:meta></office:document-meta>'),
        ("META-INF/manifest.xml", f'<manifest:manifest xmlns:manifest="{manifest}" manifest:version="1.3">'
         f'<manifest:file-entry manifest:full-path="/" manifest:media-type="{ODT_TYPE}"/>'
         '<manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>'
         '<manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/></manifest:manifest>'),
    ], first_stored=True)


def pdf_string(text: str) -> str:
    return text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def pdf_book(title: str = TITLE, contents: list[tuple[str, tuple[str, ...]]] | None = None) -> bytes:
    objects = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [4 0 R 6 0 R] /Count 2 >>",
               b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"]
    for index, (heading, body) in enumerate(chapters("PDF") if contents is None else contents, 1):
        lines = [f"BT /F1 23 Tf 54 704 Td ({pdf_string(heading)}) Tj /F1 13 Tf 0 -36 Td"]
        for paragraph in body:
            lines.extend(f"({pdf_string(line)}) Tj 0 -18 Td" for line in wrap(paragraph, 68))
            lines.append("0 -12 Td")
        lines.append(f"0 -36 Td (SeaReader sample - page {index}) Tj ET")
        content = "\n".join(lines).encode("ascii")
        objects.append((f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
                        f"/Resources << /Font << /F1 3 0 R >> >> /Contents {3 + index * 2} 0 R >>").encode("ascii"))
        objects.append(f"<< /Length {len(content)} >>\nstream\n".encode("ascii") + content + b"\nendstream")
    objects.append(f"<< /Title ({pdf_string(title)}) /Author ({AUTHOR}) >>".encode("ascii"))
    result = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for index, entry in enumerate(objects, 1):
        offsets.append(len(result))
        result.extend(f"{index} 0 obj\n".encode("ascii") + entry + b"\nendobj\n")
    xref = len(result)
    result.extend(f"xref\n0 {len(offsets)}\n0000000000 65535 f \n".encode("ascii"))
    result.extend("".join(f"{offset:010d} 00000 n \n" for offset in offsets[1:]).encode("ascii"))
    result.extend(f"trailer\n<< /Size {len(offsets)} /Root 1 0 R /Info 8 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode("ascii"))
    return bytes(result)


def print_replica_pdf() -> bytes:
    return pdf_book(PRINT_REPLICA_TITLE, [
        ("Page 1: The Sounding Line", (
            "Print Replica marker AZW4 1. This fixed page keeps the text and its physical position together.",
            "After a cold night, Elin crossed the empty beach with a sounding pole and a pencil. Fresh bands of sand stretched between the stone steps and the water.",
            "She set the pole against the first marker and wrote down the depth. A small current moved under its base, so she repeated the reading before marking the first square.",
            "Near the wooden piling, a loose rope had caught on a rib of the old landing. She untied it and made a loop above the reach of the smallest waves.",
            "A keeper had once painted a black line across the piling. After several tides the paint had grown thin, but its lower edge was still straight enough to measure.",
            "Elin recorded the distance between the line and the present water level. Each measurement went on a separate line so a later keeper could see where it was taken.",
            "Before leaving the beach she copied the boat names from the schedule pinned outside the shed. The names would help someone match her readings to the day's traffic.",
            "When the clouds lifted, the channel became easier to trace. A darker strip of water curved around the far bank while a wider strip continued toward the harbor.",
            "She kept the first measurements untouched and drew a light arrow across the blank part of the page. The arrow was a guide for her walk, separate from the numbers.",
        )),
        ("Page 2: Across the Bar", (
            "Print Replica marker AZW4 2. Search for this line to verify the second physical page.",
            "Across the bar, a small tug waited for enough depth to turn. Elin could hear the engine as she compared her sketch with the pilings on the opposite shore.",
            "The later measurements had risen a little. She checked that the pencil marks did not mistake the line of the wake for the line made by water standing against the bank.",
            "She left spaces between the morning and afternoon observations. Those spaces would let the next keeper add a note without crossing through a number.",
            "The watch bell rang once. Along the outside wall of the cottage, the tide calendar and the row of spare keys were sheltered underneath a narrow board.",
            "Elin drew the two bearings again, this time looking from the doorway. A wedge of light fell across the notebook and made both pencil strokes easier to compare.",
            "She folded a separate copy for the crew, with the first observation marked in dark ink. The longer notebook stayed dry in a drawer beneath the spare lines.",
            "Later, another keeper could start at a single page, identify the calm water marks, and return to the other page without losing the place of either measurement.",
            "The day ended quietly. The tug moved out, the clouds darkened again, and Elin put the sounding pole beside the cottage door for the next person to carry.",
        )),
    ])


def print_replica_book() -> bytes:
    pdf = print_replica_pdf()
    # The replica directory lists one table, one section, then its PDF offset and length.
    payload = b"%MOP" + struct.pack(">IIII", 1, 1, 20, len(pdf)) + pdf
    record_size = 4096
    text_records = [payload[offset:offset + record_size] for offset in range(0, len(payload), record_size)]
    # The PalmDOC header declares uncompressed, unencrypted records followed by a MOBI v6 header.
    palm_doc = struct.pack(">HHIHHHH", 1, 0, len(payload), len(text_records), record_size, 0, 0)
    mobi = struct.pack(">4sIIIII", b"MOBI", 24, 2, 65001, 0, 6)
    records = [palm_doc + mobi, *text_records]

    header = bytearray(78)
    name = PRINT_REPLICA_TITLE.encode("ascii")
    header[:len(name)] = name
    header[60:68] = b"BOOKMOBI"
    struct.pack_into(">I", header, 68, len(records) + 1)
    struct.pack_into(">H", header, 76, len(records))
    directory = bytearray()
    offset = len(header) + len(records) * 8 + 2
    for record_id, record in enumerate(records, 1):
        directory.extend(struct.pack(">II", offset, record_id))
        offset += len(record)
    return bytes(header + directory + b"\0\0") + b"".join(records)


# Small 5×7 dot-matrix glyphs for the original image-only CBZ test pages.
GLYPHS = {
    "A": (14, 17, 17, 31, 17, 17, 17), "B": (30, 17, 17, 30, 17, 17, 30),
    "C": (14, 17, 16, 16, 16, 17, 14), "D": (30, 17, 17, 17, 17, 17, 30),
    "E": (31, 16, 16, 30, 16, 16, 31), "G": (14, 17, 16, 23, 17, 17, 14),
    "H": (17, 17, 17, 31, 17, 17, 17), "I": (14, 4, 4, 4, 4, 4, 14),
    "K": (17, 18, 20, 24, 20, 18, 17), "L": (16, 16, 16, 16, 16, 16, 31),
    "N": (17, 25, 25, 21, 19, 19, 17), "O": (14, 17, 17, 17, 17, 17, 14),
    "P": (30, 17, 17, 30, 16, 16, 16), "R": (30, 17, 17, 30, 20, 18, 17),
    "S": (15, 16, 16, 14, 1, 1, 30), "T": (31, 4, 4, 4, 4, 4, 4),
    "U": (17, 17, 17, 17, 17, 17, 14), "W": (17, 17, 17, 21, 21, 27, 17),
    "Z": (31, 1, 2, 4, 8, 16, 31), "0": (14, 17, 19, 21, 25, 17, 14),
    "1": (4, 12, 4, 4, 4, 4, 14), "2": (14, 17, 1, 2, 4, 8, 31), " ": (0,) * 7,
}


def comic_page(page: int, caption: str, accent: tuple[int, int, int]) -> bytes:
    width, height = 624, 864
    paper = (250, 247, 237)
    ink = (24, 36, 51)
    pixels = bytearray(bytes(paper) * (width * height))

    def rectangle(x: int, y: int, w: int, h: int, color: tuple[int, int, int]) -> None:
        row = bytes(color) * w
        for line in range(y, y + h):
            offset = (line * width + x) * 3
            pixels[offset:offset + len(row)] = row

    def label(value: str, y: int, scale: int) -> None:
        x = (width - (len(value) * 6 - 1) * scale) // 2
        for character in value:
            for row, mask in enumerate(GLYPHS[character]):
                for column in range(5):
                    if mask & (16 >> column):
                        rectangle(x + column * scale, y + row * scale, scale, scale, ink)
            x += 6 * scale

    rectangle(0, 0, width, 22, accent)
    label(f"HARBOR PAGE {page}", 99, 6)
    rectangle(72, 219, 480, 318, (210, 224, 226))
    rectangle(72, 460, 480, 77, accent)
    rectangle(298, 331, 28, 129, paper)
    rectangle(291, 313, 42, 20, ink)
    rectangle(302, 303, 20, 10, accent)
    label(caption, 636, 5)
    label("SEAREADER CBZ", 752, 3)

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    stride = width * 3
    rows = b"".join(b"\0" + pixels[offset:offset + stride] for offset in range(0, len(pixels), stride))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def comic_book() -> bytes:
    return archive([
        ("ComicInfo.xml", f"<ComicInfo><Title>{TITLE}</Title><Writer>{AUTHOR}</Writer></ComicInfo>"),
        ("panels/10.png", comic_page(10, "WATER NOTES", (58, 119, 132))),
        ("panels/2.png", comic_page(2, "DOCK WATCH", (171, 101, 47))),
        ("panels/1.png", comic_page(1, "LANTERN ON", (45, 108, 106))),
    ])


def bounded_download(url: str, maximum: int, *, accept: str) -> bytes:
    request = Request(url, headers={"User-Agent": "SeaReader-FormatFeed/1.0", "Accept": accept})
    with urlopen(request, timeout=20) as response:
        data = response.read(maximum + 1)
    if len(data) > maximum:
        raise ValueError("Upstream test fixture exceeds the download size limit")
    return data


def kindle_fixture(path: Path, asset: str, expected: str) -> bytes:
    if path.is_file() and path.stat().st_size <= MAX_KINDLE_BYTES:
        cached = path.read_bytes()
        if hashlib.sha256(cached).hexdigest() == expected:
            return cached

    raw = f"https://raw.githubusercontent.com/bfabiszewski/libmobi/{LIBMOBI_REVISION}/tests/samples/{asset}"
    api = f"https://api.github.com/repos/bfabiszewski/libmobi/contents/tests/samples/{asset}?ref={LIBMOBI_REVISION}"
    attempts = ((raw, False), (raw, False), (api, True))
    errors = []
    for url, metadata in attempts:
        try:
            if metadata:
                response = json.loads(bounded_download(api, MAX_KINDLE_BYTES * 2, accept="application/vnd.github+json"))
                data = base64.b64decode("".join(response["content"].split()), validate=True)
            else:
                data = bounded_download(url, MAX_KINDLE_BYTES, accept="application/octet-stream")
            if len(data) > MAX_KINDLE_BYTES or hashlib.sha256(data).hexdigest() != expected:
                raise ValueError("SHA-256 failed to match the pinned Kindle test fixture")
            return data
        except (OSError, HTTPException, ValueError, KeyError, TypeError) as error:
            errors.append(str(error))
    raise RuntimeError(f"Could not verify libmobi fixture {asset}: {'; '.join(errors)}")


def write_fixture(path: Path, data: bytes) -> None:
    if path.is_file() and path.stat().st_size == len(data) and path.read_bytes() == data:
        return
    output = tempfile.NamedTemporaryFile(dir=path.parent, prefix=path.name + ".", delete=False)
    pending = Path(output.name)
    try:
        with output:
            output.write(data)
        pending.replace(path)
    finally:
        pending.unlink(missing_ok=True)


def generate(destination: Path) -> list[tuple[str, str, str]]:
    """Write local fixtures and return (filename, title, media type) in feed order."""
    destination = Path(destination)
    destination.mkdir(parents=True, exist_ok=True)
    authored = (
        ("txt", "TXT", "text/plain", text_book()),
        ("epub", "EPUB", EPUB_TYPE, epub_book()),
        ("pdf", "PDF", "application/pdf", pdf_book()),
        ("fb2", "FB2", FB2_TYPE, fb2_book("FB2")),
        ("fb2.zip", "FB2.ZIP", "application/zip", archive([("harbor-notes.fb2", fb2_book("FB2ZIP"))])),
        ("html", "HTML", "text/html", html_book()),
        ("xhtml", "XHTML", "application/xhtml+xml", xhtml_document(TITLE, reading_markup("XHTML")).encode()),
        ("docx", "DOCX", DOCX_TYPE, docx_book()),
        ("odt", "ODT", ODT_TYPE, odt_book()),
        ("cbz", "CBZ", "application/vnd.comicbook+zip", comic_book()),
    )
    rows = []
    for extension, label, media_type, data in authored:
        filename = f"harbor-notes.{extension}"
        write_fixture(destination / filename, data)
        rows.append((filename, f"{TITLE} ({label})", media_type))
    for filename, title, media_type, asset, digest in KINDLE_FIXTURES:
        path = destination / filename
        write_fixture(path, kindle_fixture(path, asset, digest))
        rows.append((filename, title, media_type))
    filename = "kindle-print-replica.azw4"
    write_fixture(destination / filename, print_replica_book())
    rows.append((filename, "Kindle Print Replica (AZW4)", "application/vnd.amazon.ebook"))
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="directory in which to build the ebook fixtures")
    for filename, title, media_type in generate(parser.parse_args().destination):
        print(f"{filename}\t{media_type}\t{title}")
