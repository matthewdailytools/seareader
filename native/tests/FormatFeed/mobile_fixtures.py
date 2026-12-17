"""Stage the existing Windows test books for the native mobile test bundles."""
import argparse
from base64 import encodebytes
from io import BytesIO
from pathlib import Path
import hashlib
import json
import struct
import tempfile
from zipfile import ZipFile

from fixtures import (
    KINDLE_FIXTURES, archive, authored_flow_epub, comic_book, docx_book, epub_book, fb2_book, html_book,
    measured_vertical_epub, odt_book, pdf_book, print_replica_book, rgb_png, rich_footnote_epub, text_book,
    write_fixture, xhtml_document,
)

from multilingual_fixtures import write_device_archive
from printed_find_fixtures import write_printed_find_fixtures

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--native-root", type=Path, required=True)
native = parser.parse_args().native_root.resolve()
ios = native / "ios" / "Tests" / "Fixtures"
android = native / "android" / "app" / "src" / "androidTest" / "assets"
checkout = Path(__file__).resolve().parents[3]
temp = Path(tempfile.gettempdir()).resolve()
for target in (ios, android):
    destination = target.resolve()
    if destination.is_relative_to(checkout) or not destination.is_relative_to(temp):
        parser.error("Generate mobile fixtures in a disposable project under the system temporary directory.")

write_printed_find_fixtures(ios)
styled_note_book = rich_footnote_epub()
fixed_note_book = rich_footnote_epub(fixed_only=True)
for target in (ios, android):
    target.mkdir(parents=True, exist_ok=True)
    write_fixture(target / "harbor-notes.epub", epub_book())
    write_fixture(target / "mobile-rich-footnote.epub", styled_note_book)
    write_fixture(target / "mobile-rich-footnote-fixed.epub", fixed_note_book)
    write_fixture(target / "mobile-outline.pdf", pdf_book(outline=True))
    write_fixture(target / "mobile-odt-visible-text.odt", odt_book(hidden_text=True))

# Optional real Kindle samples may already be staged for Android.
for name in ("kindle-kf8.azw3", "kindle-ncx.azw",
             "sample-unicode-huffdic.mobi", "sample-unicode-uncompressed.mobi"):
    source = android / name
    if source.is_file():
        write_fixture(ios / name, source.read_bytes())

(ios / "mixed-share").mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(prefix="seareader-mobile-share-") as scratch:
    share_archive = Path(scratch) / "books.zip"
    write_device_archive(share_archive, mixed_share=True)
    with ZipFile(share_archive) as batch:
        for name in batch.namelist():
            if name.startswith("mixed-share/"):
                write_fixture(ios / name, batch.read(name))

for target in (ios, android):
    write_fixture(target / "mobile-duplicate-page-labels.pdf", pdf_book(page_labels=("1", "1")))
note_pages = [("Upper passage", ("The cropped PDF retains its selectable text.",)),
              ("Second physical page", ("This passage has no note.",))]
for rotation in (0, 90, 180, 270):
    write_fixture(ios / f"mobile-annotation-rotation-{rotation}.pdf",
                  pdf_book("Cropped PDF note", note_pages, crop_box=(24, 36, 553, 749), rotation=rotation))
outline_text = ("Between the outline targets.",) * 17 + ("Lower outline target",)
outline_pages = [
    ("Upper outline target", outline_text),
    ("Second physical page", ("Both outline entries target the first page.",)),
]
positioned_outline = pdf_book("Harbor outline positions", outline_pages, same_page_outline=True)
positioned_replica = print_replica_book(pdf=positioned_outline)
mixed_outline = pdf_book("Harbor mixed outline", outline_pages, same_page_outline=True, include_fit_outline=True)
mixed_replica = print_replica_book(pdf=mixed_outline)
for target in (ios, android):
    write_fixture(target / "mobile-positioned-outline.pdf", positioned_outline)
    write_fixture(target / "mobile-positioned-outline.azw4", positioned_replica)
    write_fixture(target / "mobile-mixed-outline.pdf", mixed_outline)
    write_fixture(target / "mobile-mixed-outline.azw4", mixed_replica)

with ZipFile(BytesIO(epub_book())) as source:
    emphasis_parts = [(name, source.read(name)) for name in source.namelist()]
emphasis_markup = b'<p><strong>Bold start ' + b'lantern ' * 200 + b'Bold end</strong> <em>Harbor italic</em> Daybreak</p>'
emphasis_markup += (
    b'<p class="weight"><span>CSS weight</span> <strong class="plain" id="reset" style="font-weight: 700">'
    b'CSS reset</strong></p><figure><img src="emphasis.png" alt="Harbor plate"/></figure>'
    b'<p><span style="font-style: italic">Inline tilt</span> '
    b'<a href="#reset"><strong><em>Return to reset</em></strong></a></p>'
    b'<p><span class="linked-wins">Later sheet</span> <span class="embedded-wins">Later style</span></p>'
)
emphasis_parts = dict(emphasis_parts)
emphasis_parts["EPUB/package.opf"] = emphasis_parts["EPUB/package.opf"].replace(
    b'</manifest>', b'<item id="emphasis" href="emphasis.css" media-type="text/css"/>'
    b'<item id="plate" href="emphasis.png" media-type="image/png"/></manifest>'
)
emphasis_parts["EPUB/chapter-1.xhtml"] = emphasis_parts["EPUB/chapter-1.xhtml"].replace(
    b'</head>', b'<style>.linked-wins {font-weight: normal}</style>'
    b'<link rel="stylesheet" href="emphasis.css"/>'
    b'<style>.embedded-wins {font-style: italic}</style></head>'
).replace(b'</body>', emphasis_markup + b'</body>')
emphasis_parts["EPUB/emphasis.css"] = (
    b'.weight > span {font-weight: 700} .plain {font-weight: normal !important}'
    b'.linked-wins {font-weight: bold} .embedded-wins {font-style: normal}'
)
with ZipFile(BytesIO(comic_book())) as comic:
    emphasis_parts["EPUB/emphasis.png"] = comic.read("panels/1.png")
emphasis_book = archive(list(emphasis_parts.items()), first_stored=True)
for target in (ios, android):
    write_fixture(target / "mobile-epub-emphasis.epub", emphasis_book)

with ZipFile(BytesIO(epub_book())) as source:
    direction_parts = {name: source.read(name) for name in source.namelist()}
direction_parts["EPUB/chapter-1.xhtml"] = xhtml_document(
    "Book Directions",
    '<p id="inherited">SeaReader B12 مرحبًا.</p>'
    '<p id="explicit-left" dir="ltr">مرحبا من اليسار.</p>'
    '<p id="automatic" dir="auto"><span lang="en">Natural English direction.</span></p>'
    '<section dir="ltr"><p id="nested">النص من القسم.</p>'
    '<p id="explicit-right" dir="rtl">Right within a left section.</p></section>'
    '<p id="style-override" class="force-left" dir="rtl" style="direction:rtl">هذا سطر ذو نمط.</p>'
    '<p id="after">Ends in the inherited direction.</p>',
).encode("utf-8").replace(b'<html ', b'<html dir="rtl" ', 1).replace(
    b'<body>', b'<body lang="en" xml:lang="ar">', 1,
).replace(
    b'</head>', b'<style>.force-left { direction:ltr !important }</style></head>', 1,
)
direction_book = archive(list(direction_parts.items()), first_stored=True)
for target in (ios, android):
    write_fixture(target / "mobile-epub-paragraph-direction.epub", direction_book)
direction_parts["EPUB/package.opf"] = direction_parts["EPUB/package.opf"].replace(
    b'<itemref idref="ch2"/>', b'<itemref idref="ch2" properties="rendition:layout-pre-paginated"/>',
)
write_fixture(android / "mobile-epub-mixed-paragraph-direction.epub",
              archive(list(direction_parts.items()), first_stored=True))

with ZipFile(BytesIO(epub_book())) as source:
    artwork_parts = {name: source.read(name) for name in source.namelist()}
artwork_parts["EPUB/package.opf"] = artwork_parts["EPUB/package.opf"].replace(
    b'</manifest>', b'<item id="artwork" href="harbor-artwork.png" media-type="image/png"/></manifest>',
)
artwork_parts["EPUB/harbor-artwork.png"] = rgb_png(
    600, 600, (bytes([27, 85, 151]) * 300 + bytes([225, 142, 64]) * 300) * 600,
)
for layout in ("horizontal", "vertical"):
    markup = '<p>Illustration at the harbor.</p>' if layout == "horizontal" else '<p>港の挿絵。</p>'
    markup += '<figure><img src="harbor-artwork.png" alt="Harbor inspection plate"/></figure>'
    markup += '<p>Text after the artwork.</p>' if layout == "horizontal" else '<p>挿絵のあとの本文。</p>'
    chapter = xhtml_document("Harbor artwork", markup)
    if layout == "vertical":
        chapter = chapter.replace("</head>", "<style>body { writing-mode: vertical-rl; }</style></head>")
    artwork_parts["EPUB/chapter-1.xhtml"] = chapter.encode("utf-8")
    write_fixture(android / f"mobile-epub-illustration-{layout}.epub",
                  archive(list(artwork_parts.items()), first_stored=True))


for extension, data in {
    "txt": text_book(),
    "pdf": pdf_book(),
    "fb2": fb2_book("FB2"),
    "fb2.zip": archive([("harbor-notes.fb2", fb2_book("FB2ZIP"))]),
    "html": html_book(),
    "docx": docx_book(),
    "odt": odt_book(),
    "cbz": comic_book(),
    "azw4": print_replica_book(outline=True),
}.items():
    write_fixture(ios / f"harbor-notes.{extension}", data)
    if extension in {"pdf", "fb2", "fb2.zip", "html", "docx", "odt", "cbz", "azw4"}:
        write_fixture(android / f"harbor-notes.{extension}", data)

def kindle_number(value: int) -> bytes:
    parts = [0x80 | (value & 127)]
    value >>= 7
    while value:
        parts.append(value & 127)
        value >>= 7
    return bytes(reversed(parts))

def kindle_index(tags: bytes, entries: list[bytes], labels: int = 0) -> list[bytes]:
    header = bytearray(192)
    header[:4] = b"INDX"
    struct.pack_into(">I", header, 4, len(header))
    struct.pack_into(">I", header, 24, 1)
    struct.pack_into(">I", header, 52, labels)
    descriptors = b"TAGX" + struct.pack(">II", 12 + len(tags), 1) + tags
    payload = bytearray(192)
    payload[:4] = b"INDX"
    struct.pack_into(">I", payload, 4, len(payload))
    offsets = []
    for row in entries:
        offsets.append(len(payload))
        payload.extend(row)
    struct.pack_into(">II", payload, 20, len(payload), len(entries))
    payload.extend(b"IDXT" + b"".join(struct.pack(">H", offset) for offset in offsets))
    return [bytes(header) + descriptors, bytes(payload)]


def mobile_palmdoc_fixture(*, illustrated=False, indexed=True) -> bytes:
    left = ('<html><head><style>.dispatch { font-weight: bold; font-style: italic; }'
            'h1.opening { font-style: italic; }</style></head>'
            '<body><h1 class="opening">Harbor dispatch</h1><p>Café — AAA').encode("cp1252")
    right = (b'</p><h2>Harbor return</h2><p class="dispatch">Final '
             b'<span style="font-weight: normal">entry.</span></p></body></html>')
    if illustrated:
        right = right.replace(b'</p><h2>', b'</p><img recindex="00002" alt="Harbor diagram"><p>After illustration</p><h2>', 1)
    def literals(data: bytes) -> bytes:
        return b"".join(bytes([len(data[i:i + 8])]) + data[i:i + 8] for i in range(0, len(data), 8))
    # Repeat the previous three bytes, then encode the two-byte sequence " X".
    records = [literals(left) + bytes([0x80, 0x18, 0xD8]), literals(right)]
    palm = struct.pack(">HHIHHHH", 2, 0, len(left) + 5 + len(right), len(records), 4096, 0, 0)
    mobi = bytearray(16 + 0xe8)
    mobi[:16] = palm
    struct.pack_into(">4sIIIII", mobi, 16, b"MOBI", 0xe8, 2, 1252, 0, 6)
    struct.pack_into(">I", mobi, 0xf4, 3 if indexed else 0xffffffff)
    names = [name.encode("cp1252") for name in ("Départ du port", "Retour au port")]
    label_offsets = [0, len(kindle_number(len(names[0]))) + len(names[0])]
    raw_markup = left + b"AAA X" + right
    positions = [raw_markup.index(b"<h1 "), raw_markup.index(b"<h2>")]
    contents = [b"\x01" + str(i).encode() + b"\x07" + kindle_number(position) +
                kindle_number(label_offsets[i]) + kindle_number(i)
                for i, position in enumerate(positions)]
    tags = bytes([1, 1, 1, 0, 3, 1, 2, 0, 4, 1, 4, 0, 0, 0, 0, 1])
    records.insert(0, bytes(mobi))
    records.extend(kindle_index(tags, contents, labels=1))
    records.append(b"".join(kindle_number(len(name)) + name for name in names))
    header = bytearray(78)
    header[:15] = b"Harbor dispatch"
    header[60:68] = b"BOOKMOBI"
    struct.pack_into(">H", header, 76, len(records))
    offset = len(header) + len(records) * 8 + 2
    directory = bytearray()
    for index, record in enumerate(records, 1):
        directory.extend(struct.pack(">II", offset, index))
        offset += len(record)
    return bytes(header + directory + b"\0\0") + b"".join(records)


def mobile_kf8_fixture(*, huff=False, prelude=False, illustrated=False, svg_image=False, styled_flow=False, important=False) -> bytes:
    markup = bytearray()
    skeletons = []
    fragments = []
    navigation = []
    titles = bytearray()
    for index_number, chapter in enumerate(("Harbor dawn", "Harbor dusk")):
        start = len(markup)
        a = b"<html><body>"
        if styled_flow:
            a = (b'<html><head><link rel="stylesheet" href="kindle:flow:0099?mime=text/css"/>'
                 b'<link rel="stylesheet" href="kindle:flow:0001?mime=text/css"/>'
                 b'<style>.quiet { font-style: normal; }</style></head><body>')
        if important and index_number == 1:
            head_styles = (b'<link rel="stylesheet" media="print" href="kindle:flow:0001?mime=text/css"/>'
                           b'<link rel="stylesheet" media="print" href="kindle:flow:0002?mime=text/css"/>'
                           b'<style media="print">.linked {font-weight: normal !important;} '
                           b'.printed {font-style: italic;}</style>'
                           b'<style media="print, only SCREEN">.inline-screen {font-style: italic;}</style>')
            a = a.replace(b"<head>", b"<head>" + head_styles)
            tail_styles = (b'<style>.relink {font-weight: normal;}</style>'
                           b'<style>@media print {.relink {font-weight: normal !important;}</style>'
                           b'<link rel="stylesheet" href="kindle:flow:0001?mime=text/css"/>'
                           b'<style>.after-damaged {font-style: italic;}</style>')
            a = a.replace(b"</head>", tail_styles + b"</head>")
        if important and index_number == 0:
            a = a.replace(b"<html>", b'<html class="book-root">').replace(
                b"<body>", b'<body style="font-style: italic">')
        b = b"</body></html>"
        lead = "<p>Préface isolée.</p>" if prelude and index_number == 1 else ""
        fragment = f"<h1>{chapter}</h1>{lead}<p>Réadable KF8 fragment {index_number + 1}</p>".encode()
        if index_number == 0:
            if svg_image:
                fragment += (b'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">'
                             b'<image xlink:href="kindle:embed:0002?mime=image/png" aria-label="Harbor diagram"/>'
                             b'</svg><p><strong>After</strong> <em>illustration</em></p>')
            elif illustrated:
                fragment += b'<img src="kindle:embed:0002?mime=image/png" alt="Harbor diagram"/><p>After illustration</p>'
        if important and index_number == 0:
            fragment += (b'<div class="section-weight"><h2>Root styles</h2>'
                         b'<p>InheritedRoot</p><p style="font-weight: normal; font-style: normal">RootReset</p></div>')
        if styled_flow and index_number == 0:
            fragment += (b'<p class="signal">Beacon <span class="quiet" style="font-weight: normal">tide</span>'
                         b' <span style="font-style: normal">log</span></p>')
        if styled_flow and index_number == 1:
            fragment += (b'<p class="signal chapter">Before chapter anchor <span class="note">Direct</span> '
                         b'<i><span class="note">Nested</span></i></p><p>Daybreak</p>')
            target = fragment.index(b"chapter anchor")
            if important:
                fragment += (b'<p><span id="major" class="priority" style="font-weight: normal; font-style: normal !important">'
                             b'Priority</span> <span id="cascade" class="cascade">IDWeight</span> '
                             b'<span class="repeat">RepeatedClass</span> '
                             b'<span class="visible">ScreenOnly</span> '
                             b'<span class="seen">AfterMedia</span> '
                             b'<span class="linked">LinkedScreen</span> '
                             b'<span class="inline-screen">InlineScreen</span> '
                             b'<span class="printed">InlinePrint</span> '
                             b'<span class="link-print">LinkedPrint</span> '
                             b'<span class="relink">LinkedAgain</span> '
                             b'<span class="after-damaged">IndependentSheet</span> '
                             b'<span style="background:url(data:image/png;font-weight:bold;); font-style:italic">InlineURL</span> '
                             b'<span class="quoted">QuotedStyle</span> '
                             b'<span style="font-weight:bold !important; font-weight:normal">'
                             b'Author</span></p><p><strong><em>'
                             b'<span style="font-weight:initial; font-style:unset">TiltOnly</span> '
                             b'<span style="font-style:initial; font-weight:inherit !important; font-weight:normal">'
                             b'WeightOnly</span></em></strong> '
                             b'<strong style="font-weight:inherit"><em style="font-style:unset">PlainChild</em></strong></p>'
                             b'<div class="outer"><div class="relay"><div class="relay">'
                             b'<span class="word">NestedRelay</span></div>'
                             b'<span class="word">DirectRelay</span></div></div>'
                             b'<div class="relay"><span class="word">OutsideRelay</span></div>')
        else:
            target = 0 if index_number == 0 else fragment.index("<p>Réadable".encode())
        title = ("Départ à l’aube", "Retour au crépuscule")[index_number].encode()
        label_offset = len(titles)
        titles.extend(kindle_number(len(title)) + title)
        navigation.append(b"\x01" + str(index_number).encode() + b"\x0f" + kindle_number(0) +
                          kindle_number(label_offset) + kindle_number(index_number) +
                          kindle_number(index_number) + kindle_number(target))
        markup.extend(a + b + fragment)
        name = f"SKEL{index_number}".encode()
        skeletons.append(bytes([len(name)]) + name + bytes([3]) + kindle_number(1) + kindle_number(start) + kindle_number(len(a + b)))
        position = str(start + len(a)).encode()
        fragments.append(bytes([len(position)]) + position + bytes([3]) + kindle_number(index_number) + kindle_number(0) + kindle_number(len(fragment)))

    text_end = len(markup)
    if styled_flow and important:
        markup.extend(b"\xef\xbb\xbf#major {font-weight: 700 ! important; font-style: italic !important;}"
                      b".priority {font-weight: normal !important;}"
                      b"#cascade {font-weight: bold;}" + b".cascade" * 11 +
                      b" {font-weight: normal;} .repeat.repeat {font-style: italic;} .repeat {font-style: normal;}"
                      b".book-root {font-weight: bold;} .section-weight {font-weight: normal;}"
                      b".outer > .relay .word {font-weight: bold;}"
                      b".outer > .relay > .word {font-style: italic; font-weight: normal;}"
                      b"@media screen {.unused {font-style: normal;} .visible {font-weight: bold;}}"
                      b"@media print {.unused {font-weight: normal;} .visible {font-weight: normal !important;}}"
                      b".seen {font-style: italic;} .linked, .relink {font-weight: bold;}"
                      b'.quoted {font-family: "Name;font-style:italic;"; '
                      b'background-image: url(data:text/plain,{sample}); font-weight: bold;}')
    markup.extend((b".signal { font-weight: 700; font-style: italic; }"
                   b".chapter span.note { font-weight: normal; }"
                   b"p.chapter.signal > span.note { font-style: normal; }"
                   b".chapter > span.note { font-style: italic; }") if styled_flow else
                  b".exclude-from-text { color: red; }")
    flow_ranges = [(0, text_end), (text_end, len(markup))]
    if important:
        print_start = len(markup)
        markup.extend(b".link-print {font-weight: bold;}")
        flow_ranges.append((print_start, len(markup)))
    header = bytearray(16 + 0x108)
    struct.pack_into(">HHIHHHH", header, 0, 1, 0, len(markup), 1, 4096, 0, 0)
    struct.pack_into(">4sIIIII", header, 16, b"MOBI", 0x108, 2, 65001, 0, 8)
    struct.pack_into(">II", header, 0xC0, 6, len(flow_ranges))
    struct.pack_into(">III", header, 0xF4, 7, 4, 2)
    records = [bytes(header), bytes(markup)]
    index_tags = bytes([0, 0, 0, 1])
    records.extend(kindle_index(bytes([1, 1, 1, 0, 6, 2, 2, 0]) + index_tags, skeletons))
    records.extend(kindle_index(bytes([3, 1, 1, 0, 6, 2, 2, 0]) + index_tags, fragments))
    records.append(b"FDST" + struct.pack(">II", 12, len(flow_ranges)) +
                   b"".join(struct.pack(">II", start, end) for start, end in flow_ranges))
    ncx_tags = bytes([1, 1, 1, 0, 3, 1, 2, 0, 4, 1, 4, 0, 6, 2, 8, 0])
    records.extend(kindle_index(ncx_tags + index_tags, navigation, labels=1))
    records.append(bytes(titles))
    if huff:
        lookup = struct.pack(">I", (255 << 8) | 0x88) * 256
        table = b"HUFF" + struct.pack(">IIIII", 24, 24, 24 + len(lookup), 0, 0) + lookup + bytes(256)
        dictionary = b"CDIC" + struct.pack(">IIIHH", 16, 1, 1, 2, len(markup) | 0x8000)
        struct.pack_into(">H", header, 0, 0x4448)
        struct.pack_into(">II", header, 0x70, len(records), 2)
        records[:2] = [bytes(header), b"\xff"]
        records.extend((table, dictionary + markup))
    palm = bytearray(78)
    palm[:10] = b"Harbor KF8"
    palm[60:68] = b"BOOKMOBI"
    struct.pack_into(">H", palm, 76, len(records))
    offset = len(palm) + len(records) * 8 + 2
    directory = bytearray()
    for id, content in enumerate(records, 1):
        directory.extend(struct.pack(">II", offset, id))
        offset += len(content)
    return bytes(palm + directory + b"\0\0") + b"".join(records)


def mobile_hybrid_fixture() -> bytes:
    kf8 = mobile_kf8_fixture(huff=True, prelude=True)
    count = struct.unpack_from(">H", kf8, 76)[0]
    offsets = [struct.unpack_from(">I", kf8, 78 + index * 8)[0] for index in range(count)] + [len(kf8)]
    kf8_records = [kf8[first:last] for first, last in zip(offsets, offsets[1:])]
    legacy = (b"<html><body><h1>Legacy edition</h1><p>First legacy page.</p>"
              b"<h2>Legacy return</h2><p>Legacy-only text.</p></body></html>")
    root = bytearray(16 + 0xe8)
    struct.pack_into(">HHIHHHH", root, 0, 1, 0, len(legacy), 1, 4096, 0, 0)
    struct.pack_into(">4sIIIII", root, 16, b"MOBI", 0xe8, 2, 65001, 0, 7)
    struct.pack_into(">I", root, 0x90, 0x40)
    root.extend(b"EXTH" + struct.pack(">IIIII", 24, 1, 121, 12, 3))
    records = [bytes(root), legacy, b"BOUNDARY", *kf8_records]
    palm = bytearray(kf8[:78])
    struct.pack_into(">H", palm, 76, len(records))
    offset = len(palm) + len(records) * 8 + 2
    directory = bytearray()
    for id, content in enumerate(records, 1):
        directory.extend(struct.pack(">II", offset, id))
        offset += len(content)
    return bytes(palm + directory + b"\0\0") + b"".join(records)


def mobile_huff_fixture() -> bytes:
    first = b"<html><body><h1>Huffman Harbor</h1><p>"
    last = b"</p><h2>Return</h2><p>End of the dispatch.</p></body></html>"
    word = b"Harbor "
    dictionaries = []
    for phrases in (((first, True), (bytes([252, 252]), False)), ((last, True), (word, True))):
        offsets = bytearray()
        content = bytearray()
        for phrase, literal in phrases:
            offsets.extend(struct.pack(">H", 4 + len(content)))
            content.extend(struct.pack(">H", len(phrase) | (0x8000 if literal else 0)) + phrase)
        dictionaries.append(b"CDIC" + struct.pack(">III", 16, 4, 1) + offsets + content)
    lookup = struct.pack(">I", (255 << 8) | 0x88) * 256
    huff = b"HUFF" + struct.pack(">IIIII", 24, 24, 24 + len(lookup), 0, 0) + lookup + bytes(256)
    header = bytearray(120)
    struct.pack_into(">HHIHHHH", header, 0, 0x4448, 0, len(first) + len(word) * 2 + len(last), 1, 4096, 0, 0)
    struct.pack_into(">4sIIIII", header, 16, b"MOBI", 104, 2, 65001, 0, 6)
    struct.pack_into(">II", header, 0x70, 2, 3)
    records = [bytes(header), bytes([255, 254, 253]), huff, *dictionaries]
    palm = bytearray(78)
    palm[:14] = b"Huffman Harbor"
    palm[60:68] = b"BOOKMOBI"
    struct.pack_into(">H", palm, 76, len(records))
    offset = len(palm) + len(records) * 8 + 2
    directory = bytearray()
    for id, content in enumerate(records, 1):
        directory.extend(struct.pack(">II", offset, id))
        offset += len(content)
    return bytes(palm + directory + b"\0\0") + b"".join(records)


for target in (ios, android):
    write_fixture(target / "harbor-huff.mobi", mobile_huff_fixture())
write_fixture(ios / "harbor-reflow.azw3", mobile_kf8_fixture(prelude=True))
write_fixture(ios / "harbor-reflow-huff.azw3", mobile_kf8_fixture(huff=True, prelude=True))
write_fixture(android / "harbor-reflow.azw3", mobile_kf8_fixture())
for target in (ios, android):
    write_fixture(target / "harbor-hybrid.mobi", mobile_hybrid_fixture())
for target in (ios, android):
    write_fixture(target / "harbor-legacy.mobi", mobile_palmdoc_fixture())
write_fixture(android / "harbor-legacy-no-ncx.mobi", mobile_palmdoc_fixture(indexed=False))
cached = native.parent / "release" / "cross-platform-fixtures"
for filename, _, _, _, expected in KINDLE_FIXTURES:
    source = cached / filename
    if source.is_file():
        data = source.read_bytes()
        if hashlib.sha256(data).hexdigest() == expected:
            write_fixture(android / filename, data)
            if filename.endswith(".azw"):
                write_fixture(android / filename.replace(".azw", ".prc"), data)

for target in (ios, android):
    write_fixture(target / "mobile-rss.xml", b"""<rss version="2.0"><channel><title>Harbor Library</title>
    <item xml:base="books/"><enclosure url="harbor-notes.epub" type="application/epub+zip"/></item>
    <item><title>News</title><link>news.html</link></item>
    <item><title>Invalid download</title><enclosure url="file:///private/notes.txt"/></item>
    </channel></rss>""")
    write_fixture(target / "mobile-opds.xml", b"""<feed xmlns="http://www.w3.org/2005/Atom">
    <title>Harbor Catalog</title><link rel="next" href="next.xml"/>
    <entry><title>Harbor Notes</title><link rel="http://opds-spec.org/acquisition" href="harbor-notes.epub" type="application/epub+zip"/></entry>
    <entry><title>More</title><link href="shelf.xml" type="application/atom+xml"/></entry>
    </feed>""")


with ZipFile(BytesIO(epub_book())) as book:
    entries = {name: book.read(name) for name in book.namelist()}
first_chapter = "EPUB/chapter-1.xhtml"
package = "EPUB/package.opf"
entries[first_chapter] = entries[first_chapter].replace(
    b"</body>", (b"<p>Long first chapter marker.</p>" * 180) + b"</body>"
)
write_fixture(android / "mobile-epub-multipage.epub", archive(list(entries.items()), first_stored=True))
entries[package] = entries[package].replace(
    b'<itemref idref="ch1"/>', b'<itemref idref="ch1" linear="no"/>'
)
for target in (ios, android):
    write_fixture(target / "mobile-epub-nonlinear.epub", archive(list(entries.items()), first_stored=True))

with ZipFile(BytesIO(comic_book())) as comic:
    cover = comic.read("panels/1.png")
    decoy_cover = comic.read("panels/2.png")
def kindle_with_cover(book: bytes, *, hybrid=False, valid=True) -> bytes:
    count = struct.unpack_from(">H", book, 76)[0]
    offsets = [struct.unpack_from(">I", book, 78 + index * 8)[0] for index in range(count)] + [len(book)]
    records = [book[first:last] for first, last in zip(offsets, offsets[1:])]
    if hybrid:
        records[2:2] = [decoy_cover, cover]
        first = 2
        active = 5
    else:
        first = len(records)
        active = 0
        records.extend((decoy_cover, cover))

    def mark_header(index, base, entries):
        data = bytearray(records[index])
        exth = 16 + struct.unpack_from(">I", data, 20)[0]
        data = data[:exth]
        struct.pack_into(">I", data, 108, base)
        struct.pack_into(">I", data, 0x90, 0x40)
        data.extend(b"EXTH" + struct.pack(">II", 12 + len(entries) * 12, len(entries)))
        for tag, value in entries:
            data.extend(struct.pack(">III", tag, 12, value))
        records[index] = bytes(data)

    reference = 1 if valid else 0xfffffffe
    if hybrid:
        mark_header(0, first, [(121, active), (201, reference)])
        mark_header(active, 0xffffffff, [(201, reference)])
    else:
        mark_header(0, first, [(201, reference)])
    palm = bytearray(book[:78])
    struct.pack_into(">H", palm, 76, len(records))
    offset = len(palm) + len(records) * 8 + 2
    directory = bytearray()
    for index, record in enumerate(records, 1):
        directory.extend(struct.pack(">II", offset, index))
        offset += len(record)
    return bytes(palm + directory + b"\0\0") + b"".join(records)


for suffix, sample in (("mobi", mobile_palmdoc_fixture(illustrated=True)), ("azw3", mobile_kf8_fixture(illustrated=True))):
    illustrated = kindle_with_cover(sample)
    for target in (ios, android):
        write_fixture(target / f"mobile-illustrated.{suffix}", illustrated)


svg_illustrated_kf8 = kindle_with_cover(mobile_kf8_fixture(svg_image=True))
for target in (ios, android):
    write_fixture(target / "mobile-svg-illustrated.azw3", svg_illustrated_kf8)
styled_kf8 = mobile_kf8_fixture(styled_flow=True)
for target in (ios, android):
    write_fixture(target / "mobile-styled-flow.azw3", styled_kf8)
priority_kf8 = mobile_kf8_fixture(styled_flow=True, important=True)
for target in (ios, android):
    write_fixture(target / "mobile-priority-flow.azw3", priority_kf8)


for target in (ios, android):
    write_fixture(target / "mobile-cover.mobi", kindle_with_cover(mobile_palmdoc_fixture()))
    write_fixture(target / "mobile-cover.azw3", kindle_with_cover(mobile_kf8_fixture()))
    write_fixture(target / "mobile-cover-hybrid.mobi", kindle_with_cover(mobile_hybrid_fixture(), hybrid=True))
    write_fixture(target / "mobile-cover-missing.mobi", kindle_with_cover(mobile_palmdoc_fixture(), valid=False))


covered_fb2 = fb2_book("FB2-cover").replace(
    b"<FictionBook ", b'<FictionBook xmlns:l="http://www.w3.org/1999/xlink" ', 1
).replace(
    b"</title-info>", b'<coverpage><image l:href="#original-cover"/></coverpage></title-info>', 1
).replace(
    b"</FictionBook>",
    b'<binary id="decoy" content-type="image/png">' + encodebytes(decoy_cover) + b'</binary>'
    b'<binary id="original-cover" content-type="image/png">' + encodebytes(cover) + b'</binary></FictionBook>',
    1,
)
missing_fb2 = covered_fb2.replace(b'l:href="#original-cover"', b'l:href="#unlisted-cover"', 1)
for target in (ios, android):
    write_fixture(target / "mobile-cover.fb2", covered_fb2)
    write_fixture(target / "mobile-cover.fb2.zip", archive([("book.fb2", covered_fb2)]))
    write_fixture(target / "mobile-cover-missing.fb2", missing_fb2)
illustrated_fb2 = covered_fb2.replace(
    b"<p>Harbor ledger marker FB2-cover 1.</p>",
    '<p>Harbor ledger <image l:href="#original-cover" alt="行内插画"/>marker FB2-cover 1.</p>'
    '<image l:href="#decoy" alt="港口插画"/><image l:href="https://reader.invalid/book.png"/>'.encode(),
    1,
)
for target in (ios, android):
    write_fixture(target / "mobile-illustrated.fb2", illustrated_fb2)
    write_fixture(target / "mobile-illustrated.fb2.zip", archive([("book.fb2", illustrated_fb2)]))

for legacy in (False, True):
    with ZipFile(BytesIO(epub_book())) as book:
        entries = {name: book.read(name) for name in book.namelist()}
    opf = entries["EPUB/package.opf"]
    if legacy:
        opf = opf.replace(b"</metadata>", b'<meta name="cover" content="cover-art"/></metadata>')
    properties = b"" if legacy else b' properties="cover-image"'
    opf = opf.replace(b"</manifest>",
                      b'<item id="cover-art" href="art/cover.png" media-type="image/png"' + properties + b'/></manifest>')
    entries["EPUB/package.opf"] = opf
    entries["EPUB/art/cover.png"] = cover
    filename = "mobile-cover-v2.epub" if legacy else "mobile-cover-v3.epub"
    write_fixture(android / filename, archive(list(entries.items()), first_stored=True))

with ZipFile(BytesIO(epub_book())) as book:
    series_entries = {name: book.read(name) for name in book.namelist()}
for filename, creator, position in (
    ("series-1", "Harbor Author", "1"),
    ("series-2", "Harbor Author", "2"),
    ("series-10", "Harbor Author", "10"),
    ("series-other", "Other Author", "1"),
):
    entries = series_entries.copy()
    opf = entries[package]
    creator_start = opf.index(b"<dc:creator>")
    creator_end = opf.index(b"</dc:creator>", creator_start)
    opf = opf[:creator_start] + f"<dc:creator>{creator}".encode() + opf[creator_end:]
    if filename == "series-2":
        metadata = f'<meta name="calibre:series" content="Harbor Stories"/><meta name="calibre:series_index" content="{position}.0"/>'
    else:
        metadata = (
            '<meta property="belongs-to-collection" id="series">Harbor Stories</meta>'
            '<meta property="collection-type" refines="#series">series</meta>'
            f'<meta property="group-position" refines="#series">{position}</meta>'
        )
    entries[package] = opf.replace(b"</metadata>", metadata.encode() + b"</metadata>")
    for target in (ios, android):
        write_fixture(target / f"{filename}.epub", archive(list(entries.items()), first_stored=True))

with ZipFile(BytesIO(epub_book())) as book:
    links = {name: book.read(name) for name in book.namelist()}
links[first_chapter] = links[first_chapter].replace(
    b'<html ', b'<html xmlns:epub="http://www.idpf.org/2007/ops" ', 1
).replace(
    b"</body>", b'<p><a href="chapter-2.xhtml#ledger%20entry">Jump to the ledger entry</a></p>'
    b'<p><a href="notes.xhtml#note-one" epub:type="noteref">Read note one</a></p>'
    b'<p><a href="https://example.invalid/">External reference</a></p>'
    b'<p><a href="chapter-2.xhtml#missing">Missing reference</a></p></body>'
)
links["EPUB/chapter-2.xhtml"] = links["EPUB/chapter-2.xhtml"].replace(
    b"</body>", b"<p>" + b"Earlier ledger paragraph. " * 95 + b"</p>"
    b'<p id="ledger entry">The precise ledger target.</p></body>'
)
links["EPUB/notes.xhtml"] = (
    b'<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">'
    b'<head><title>Notes</title></head><body><aside id="note-one" epub:type="footnote">'
    b'<p>Original footnote text from outside the reading order.</p></aside></body></html>'
)
links[package] = links[package].replace(
    b"</manifest>", b'<item id="footnotes" href="notes.xhtml" media-type="application/xhtml+xml"/>'
    b'<item id="ledger-image" href="images/ledger%20plate.png" media-type="image/png"/></manifest>'
)
links["EPUB/images/ledger plate.png"] = cover
links[first_chapter] = links[first_chapter].replace(
    b'<p><a href="notes.xhtml', '<figure><img src="images/ledger%20plate.png" alt="港口图 &amp; 潮汐"/></figure>'
    '<p><a href="notes.xhtml'.encode(), 1
)
for target in (ios, android):
    write_fixture(target / "mobile-epub-links.epub", archive(list(links.items()), first_stored=True))

with ZipFile(BytesIO(epub_book())) as book:
    glossary = {name: book.read(name) for name in book.namelist()}
glossary[first_chapter] = glossary[first_chapter].replace(
    b"</body>", b"<dl><dt>Ordinary list</dt><dd>Not a glossary entry.</dd></dl></body>"
)
glossary["EPUB/chapter-2.xhtml"] = glossary["EPUB/chapter-2.xhtml"].replace(
    b"</body>", b'<section xmlns:epub="http://www.idpf.org/2007/ops" epub:type="glossary"><dl>'
    b'<dt id="tide-ledger">Tide Ledger</dt><dt>Harbor Register</dt>'
    b'<dd>A <em>daily</em> record of the tides.</dd><dd>Kept at the harbor.</dd></dl></section>'
    b'<section role="doc-glossary"><dl><dt>Sounding</dt>'
    b'<dd id="sounding">A measurement of water depth.</dd></dl></section></body>'
)
for target in (ios, android):
    write_fixture(target / "mobile-epub-glossary.epub", archive(list(glossary.items()), first_stored=True))

for layout in ("vertical", "fixed"):
    variant = glossary.copy()
    variant[package] = variant[package].replace(
        b"<dc:title>Harbor Notes</dc:title>",
        f"<dc:title>Harbor Notes ({layout})</dc:title>".encode(),
    )
    if layout == "fixed":
        variant[package] = variant[package].replace(
            b"</metadata>", b'<meta property="rendition:layout">pre-paginated</meta></metadata>'
        )
    for chapter in (first_chapter, "EPUB/chapter-2.xhtml"):
        style = (b'<style>body { writing-mode: vertical-rl; }</style>' if layout == "vertical"
                 else b'<meta name="viewport" content="width=900,height=1200"/>')
        variant[chapter] = variant[chapter].replace(b"</head>", style + b"</head>")
    for target in (ios, android):
        write_fixture(target / f"mobile-epub-glossary-{layout}.epub", archive(list(variant.items()), first_stored=True))

vertical = links.copy()
vertical[first_chapter] = vertical[first_chapter].replace(
    b"<body>", b'<body class="right-columns">'
).replace(
    b"</head>", b'<link rel="stylesheet" href="vertical.css"/></head>', 1
).replace(
    b"<h1>", b'<h1 id="start">', 1
).replace(
    b'<p><a href="chapter-2.xhtml', '<p><ruby>潮汐<rt>ちょうせき</rt></ruby> '
    '<span class="tcy">12</span></p><p><a href="chapter-2.xhtml'.encode(), 1
)
vertical["EPUB/chapter-2.xhtml"] = vertical["EPUB/chapter-2.xhtml"].replace(
    b"<body>", b'<body style="writing-mode:vertical-lr">'
)
vertical[package] = vertical[package].replace(
    b"</manifest>", b'<item id="vertical-style" href="vertical.css" media-type="text/css"/>'
    b'<item id="vertical-direction" href="direction.css" media-type="text/css"/></manifest>'
)
vertical["EPUB/vertical.css"] = b'@import url("direction.css"); span.tcy { text-combine-upright: all; }'
vertical["EPUB/direction.css"] = b'body.right-columns { -epub-writing-mode: vertical-rl; }'
vertical[first_chapter] = vertical[first_chapter].replace(
    b"<p>From the top landing", b'<p id="first-original">From the top landing', 1
)

# The two paragraphs only differ at the last UTF-16 unit of a cloud quote.
# Unit 96 is the first half of a surrogate pair. The incoming offset is stale.
cloud_prefix = "海港潮汐月" * 19 + "🐋" + ("港灣한글日本語العربيةHarbor" * 8)[:142]
cloud_quote = cloud_prefix + "乙"
assert len(cloud_quote.encode("utf-16-le")) == 480
cloud_vertical = vertical.copy()
cloud_vertical[first_chapter] = cloud_vertical[first_chapter].replace(
    b"</body>", f"<p>{cloud_prefix}甲</p><p>{cloud_quote}</p></body>".encode(), 1)
cloud_epub = archive(list(cloud_vertical.items()), first_stored=True)
cloud_book_id = "epub:" + hashlib.sha256(cloud_epub).hexdigest()
cloud_anchor = dict(type="epub", chapter=0, offset=1, context=cloud_quote)
cloud_key = json.dumps(["epub", 0, cloud_quote], ensure_ascii=False, separators=(",", ":"))
cloud_envelope = json.dumps([cloud_book_id, cloud_key], ensure_ascii=False, separators=(",", ":"))
cloud_id = hashlib.sha256(cloud_envelope.encode()).hexdigest()[:32]
for target in (ios, android):
    write_fixture(target / "cloud-vertical.epub", cloud_epub)
    write_fixture(target / "cloud-vertical.json", json.dumps(
        dict(bookID=cloud_book_id, bookmarkID=cloud_id, anchor=cloud_anchor), ensure_ascii=False).encode())
    write_fixture(target / "cloud-big5.txt", ("臺灣舊書館，海港與燈塔。繁體中文閱讀記錄。" * 5).encode("big5"))

printed = links.copy()
printed[first_chapter] = printed[first_chapter].replace(
    b"<h1>", b'<h1 id="first-original">', 1
)
printed["EPUB/nav.xhtml"] = printed["EPUB/nav.xhtml"].replace(
    b"</body>", b'<nav epub:type="page-list"><ol>'
    b'<li><a href="chapter-1.xhtml#first-original">2</a></li>'
    b'<li><a href="chapter-2.xhtml#ledger%20entry">2</a></li>'
    b'<li><a href="chapter-2.xhtml">12</a></li>'
    b'<li><a href="chapter-2.xhtml#missing">3</a></li>'
    b'<li><a href="https://example.invalid/">4</a></li>'
    b'</ol></nav></body>'
)
legacy_printed = printed.copy()
legacy_printed[package] = legacy_printed[package].replace(
    b'version="3.0"', b'version="2.0"', 1
).replace(
    b' properties="nav"', b"", 1
).replace(
    b'</manifest><spine>',
    b'<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest><spine toc="ncx">'
)
legacy_printed["EPUB/toc.ncx"] = (
    b'<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head/>'
    b'<docTitle><text>Harbor Notes</text></docTitle><navMap/>'
    b'<pageList><navLabel><text>Pages</text></navLabel>'
    b'<pageTarget type="normal" value="2" id="p1"><navLabel><text>2</text></navLabel><content src="chapter-1.xhtml#first-original"/></pageTarget>'
    b'<pageTarget type="normal" value="2" id="p2"><navLabel><text>2</text></navLabel><content src="chapter-2.xhtml#ledger%20entry"/></pageTarget>'
    b'<pageTarget type="normal" value="12" id="p3"><content src="chapter-2.xhtml"/></pageTarget>'
    b'<pageTarget type="normal" value="3" id="bad"><content src="chapter-2.xhtml#missing"/></pageTarget>'
    b'</pageList></ncx>'
)
for target in (ios, android):
    write_fixture(target / "epub-printed-modern.epub", archive(list(printed.items()), first_stored=True))
    write_fixture(target / "epub-printed-legacy.epub", archive(list(legacy_printed.items()), first_stored=True))

def reflow_passage(number: int) -> str:
    return (f'<p id="passage-{number:03d}"><strong>Passage {number:03d}:</strong> At the mouth of the inlet, the watch '
            'waits for the ferry灯 light before dawn. 潮汐过后，海湾里浮起了白雾。 '
            '<em>The harbour master records the change of wind.</em> 🌊 The boats have returned.</p>')


measured_epub = printed.copy()
measured_epub[package] = measured_epub[package].replace(
    b'<dc:title>Harbor Notes</dc:title>', b'<dc:title>Measured EPUB Harbor QA</dc:title>'
)
measured_epub[first_chapter] = xhtml_document(
    "Harbor Gates", '<h1 id="first-original">Harbor Gates</h1><p id="opening">Origin at the cedar gate.</p>'
    '<p><a href="notes.xhtml#note-one" epub:type="noteref">Read note one</a></p>'
    '<p><a href="chapter-2.xhtml#ledger-entry">Jump to the ledger entry</a></p>'
    '<p><strong><em>Keeper’s dispatch</em></strong> Ember, undimmed, by the shore.</p>'
    '<figure><img src="images/ledger%20plate.png" alt="Harbor reflow plate"/></figure>'
    '<p id="after-plate">After the harbor diagram.</p>'
    + "".join(reflow_passage(number) for number in range(1, 37)), epub_nav=True,
).encode()
measured_epub["EPUB/chapter-2.xhtml"] = xhtml_document(
    "Watch Ledger", '<h1>Watch Ledger</h1><p id="ledger-start">First line of the night watch.</p>'
    + "".join(reflow_passage(number) for number in range(37, 65))
    + '<p id="ledger-entry">The precise ledger target.</p><p><em>Last Harbor Field Report.</em></p>', epub_nav=True,
).encode()
measured_epub["EPUB/nav.xhtml"] = (measured_epub["EPUB/nav.xhtml"]
    .replace(b'Chapter 1: The Lighthouse', b'Harbor Gates')
    .replace(b'Chapter 2: The Tide Ledger', b'Watch Ledger')
    .replace(b'ledger%20entry', b'ledger-entry')
    .replace(b'<li><a href="chapter-2.xhtml#missing">3</a></li>', b'')
    .replace(b'<li><a href="https://example.invalid/">4</a></li>', b''))
write_fixture(android / "measured-epub-harbor.epub", archive(list(measured_epub.items()), first_stored=True))

vertical["EPUB/nav.xhtml"] = printed["EPUB/nav.xhtml"].replace(
    b'<nav epub:type="page-list"><ol>',
    b'<nav epub:type="page-list"><ol><li><a href="chapter-1.xhtml#start">1</a></li>', 1
)
vertical["EPUB/nav.xhtml"] = vertical["EPUB/nav.xhtml"].replace(
    b'Chapter 1: The Lighthouse</a></li>',
    b'Chapter 1: The Lighthouse</a><ol><li><a href="chapter-1.xhtml#first-original">'
    b'The top landing</a></li></ol></li>', 1
).replace(
    b'Chapter 2: The Tide Ledger</a></li>',
    b'Chapter 2: The Tide Ledger</a><ol><li><a href="chapter-2.xhtml#ledger%20entry">'
    b'The ledger target</a></li></ol></li>', 1
)
for target in (ios, android):
    write_fixture(target / "mobile-vertical.epub", archive(list(vertical.items()), first_stored=True))
for progression in ("rtl", "ltr"):
    measured_vertical = measured_vertical_epub(progression)
    for target in (ios, android):
        write_fixture(target / f"mobile-measured-vertical-{progression}.epub", measured_vertical)
for vertical_flow in (False, True):
    flow_name = "vertical" if vertical_flow else "horizontal"
    flow_book = authored_flow_epub(vertical=vertical_flow)
    for target in (ios, android):
        write_fixture(target / f"mobile-authored-flow-{flow_name}.epub", flow_book)
cascade = vertical.copy()
cascade["EPUB/direction.css"] = (
    b'html > body.right-columns { -epub-writing-mode: vertical-rl !important; writing-mode: horizontal-tb; }'
    b'body.right-columns { writing-mode: definitely-invalid !important; }'
    b'body { writing-mode: horizontal-tb !important; }'
)
cascade["EPUB/vertical.css"] = (
    b'@import url("direction.css"); p > span.tcy.numeric { text-combine-upright: all !important; text-combine-upright: none; }'
    b'p > span.no-combine { text-combine-upright: none !important; }'
    b'body.right-columns span.descendant { text-combine-upright: all; }'
)
cascade[first_chapter] = cascade[first_chapter].replace(
    b'<body class="right-columns">', b'<body class="right-columns" style="writing-mode:horizontal-tb">'
).replace(
    b'<span class="tcy">12</span>',
    b'<span class="tcy numeric" style="text-combine-upright:none">12</span>'
    b' <span class="no-combine" style="text-combine-upright:all">34</span>'
    b' <em><span class="descendant">56</span></em>'
    b' <em><span class="tcy numeric" style="text-combine-upright:none">78</span></em>'
)
left_chapter = "EPUB/chapter-2.xhtml"
cascade[left_chapter] = cascade[left_chapter].replace(
    b"</head>", b'<style>body > main.left-columns { writing-mode: vertical-rl !important; }</style></head>'
).replace(
    b'<body style="writing-mode:vertical-lr">',
    b'<body><main class="left-columns" style="writing-mode:vertical-lr !important; writing-mode:horizontal-tb">'
).replace(b"</body>", b"</main></body>")
mixed = "EPUB/mixed-direction.xhtml"
cascade[mixed] = (
    b'<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Mixed direction</title>'
    b'<style>body > section.side-note { writing-mode: vertical-rl; }</style></head>'
    b'<body><section class="side-note"><p>Side note.</p></section><p>Horizontal chapter text.</p></body></html>'
)
cascade[package] = cascade[package].replace(
    b'</manifest>', b'<item id="mixed-direction" href="mixed-direction.xhtml" media-type="application/xhtml+xml"/></manifest>'
).replace(b'</spine>', b'<itemref idref="mixed-direction"/></spine>')
for target in (ios, android):
    write_fixture(target / "mobile-vertical-cascade.epub", archive(list(cascade.items()), first_stored=True))

vertical_legacy = vertical.copy()
vertical_legacy[package] = vertical_legacy[package].replace(
    b'version="3.0"', b'version="2.0"', 1
).replace(
    b' properties="nav"', b"", 1
).replace(
    b'</manifest><spine>',
    b'<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest><spine toc="ncx">'
)
vertical_legacy["EPUB/toc.ncx"] = legacy_printed["EPUB/toc.ncx"].replace(
    b'<navMap/>',
    b'<navMap><navPoint id="c1"><navLabel><text>Chapter 1: The Lighthouse</text></navLabel>'
    b'<content src="chapter-1.xhtml"/><navPoint id="c1-part"><navLabel><text>The top landing</text></navLabel>'
    b'<content src="chapter-1.xhtml#first-original"/></navPoint></navPoint>'
    b'<navPoint id="c2"><navLabel><text>Chapter 2: The Tide Ledger</text></navLabel>'
    b'<content src="chapter-2.xhtml"/><navPoint id="c2-part"><navLabel><text>The ledger target</text></navLabel>'
    b'<content src="chapter-2.xhtml#ledger%20entry"/></navPoint></navPoint></navMap>'
)
write_fixture(android / "mobile-vertical-ncx.epub", archive(list(vertical_legacy.items()), first_stored=True))

fixed = printed.copy()
fixed[package] = fixed[package].replace(
    b"</metadata>", b'<meta property="rendition:layout">pre-paginated</meta></metadata>'
).replace(
    b'</manifest>', b'<item id="theme" href="fixed.css" media-type="text/css"/></manifest>'
).replace(
    b'<itemref idref="ch1"/>', b'<itemref idref="ch1" properties="rendition:page-spread-center"/>'
)
for index in (1, 2):
    name = f"EPUB/chapter-{index}.xhtml"
    fixed[name] = fixed[name].replace(
        b"</head>", b'<meta name="viewport" content="width=640,height=900"/>'
        b'<link rel="stylesheet" href="fixed.css"/></head>'
    ).replace(
        b"<body>", b'<body><div class="fixed-square"></div>'
    )
fixed["EPUB/fixed.css"] = (b'body{margin:0;background:#eee7d8;padding:32px;}'
                            b'.fixed-square{position:absolute;left:32px;top:310px;width:180px;height:140px;background:#a33754;}')
for target in (ios, android):
    write_fixture(target / "mobile-fixed-epub.epub", archive(list(fixed.items()), first_stored=True))


def fixed_thumbnail_stress_book(count=120):
    container = (
        '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
        '<rootfiles><rootfile full-path="EPUB/book.opf" media-type="application/oebps-package+xml"/>'
        '</rootfiles></container>'
    )
    manifest = []
    spine = []
    pages = []
    for index in range(1, count + 1):
        manifest.append(f'<item id="p{index}" href="p{index}.xhtml" media-type="application/xhtml+xml"/>')
        spine.append(f'<itemref idref="p{index}"/>')
        color = f'rgb({50 + index},{200 - index},{35 + index * 17 % 180})'
        page = (
            '<html xmlns="http://www.w3.org/1999/xhtml"><head>'
            '<meta name="viewport" content="width=640,height=900"/>'
            f'<title>Proof {index}</title><style>body{{background:{color};margin:0}}</style>'
            f'</head><body><h1>Proof {index}</h1></body></html>'
        )
        pages.append((f"EPUB/p{index}.xhtml", page.encode()))
    package = (
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="key">'
        '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:identifier id="key">urn:seareader:fixed-grid-test</dc:identifier>'
        '<dc:title>Fixed Grid QA</dc:title><dc:language>en</dc:language>'
        '<meta property="rendition:layout">pre-paginated</meta></metadata>'
        f'<manifest>{"".join(manifest)}</manifest><spine>{"".join(spine)}</spine></package>'
    )
    return archive([
        ("mimetype", b"application/epub+zip"),
        ("META-INF/container.xml", container.encode()),
        ("EPUB/book.opf", package.encode()),
        *pages,
    ], first_stored=True)


write_fixture(ios / "mobile-fixed-thumbnail-stress.epub", fixed_thumbnail_stress_book())


def vertical_pdf_book():
    # Write the left column first to make the test depend on the visual reading order.
    left = "港湾".encode("utf-16-be").hex().encode("ascii")
    right = "東京".encode("utf-16-be").hex().encode("ascii")
    content = b"BT /F1 30 Tf 1 0 0 1 225 470 Tm <" + left + b"> Tj 1 0 0 1 280 470 Tm <" + right + b"> Tj ET"
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Resources << /Font << /F1 4 0 R >> >> /Contents 6 0 R >>",
        b"<< /Type /Font /Subtype /Type0 /BaseFont /HeiseiMin-W3-UniJIS-UTF16-V /Encoding /UniJIS-UTF16-V /DescendantFonts [5 0 R] >>",
        b"<< /Type /Font /Subtype /CIDFontType0 /BaseFont /HeiseiMin-W3 /CIDSystemInfo << /Registry (Adobe) /Ordering (Japan1) /Supplement 7 >> /FontDescriptor 7 0 R >>",
        b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream",
        b"<< /Type /FontDescriptor /FontName /HeiseiMin-W3 /Flags 6 /FontBBox [-123 -257 1001 910] /ItalicAngle 0 /Ascent 723 /Descent -241 /CapHeight 709 /StemV 69 >>",
    ]
    pdf = bytearray(b"%PDF-1.4\n")
    offsets = [0]
    for index, obj in enumerate(objects, 1):
        offsets.append(len(pdf))
        pdf.extend(b"%d 0 obj\n" % index + obj + b"\nendobj\n")
    xref = len(pdf)
    pdf.extend(b"xref\n0 %d\n0000000000 65535 f \n" % len(offsets))
    for offset in offsets[1:]:
        pdf.extend(b"%010d 00000 n \n" % offset)
    pdf.extend(b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(offsets), xref))
    return bytes(pdf)


write_fixture(android / "mobile-vertical-text.pdf", vertical_pdf_book())
