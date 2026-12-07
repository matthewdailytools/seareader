"""Generate SeaReader's supplemental deterministic FMT-01 through FMT-04 fixtures."""

import argparse
import hashlib
import importlib.util
from pathlib import Path
import struct
import sys
import zlib


def windows_generator():
    source = Path(__file__).resolve().parents[2] / "tests" / "FormatFeed" / "fixtures.py"
    spec = importlib.util.spec_from_file_location("seareader_windows_fixtures", source)
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    return module


def make_epub(generator, contents, title, *, extra=(), fixed=False):
    manifest, spine, members, toc, pages = [], [], [], [], []
    for index, (label, markup) in enumerate(contents, start=1):
        href = f"chapter-{index}.xhtml"
        manifest.append(f'<item id="p{index}" href="{href}" media-type="application/xhtml+xml"/>')
        flow = ' properties="rendition:flow-scrolled-doc"' if fixed and index == 2 else ""
        spine.append(f'<itemref idref="p{index}"{flow}/>')
        members.append(("OPS/" + href, markup))
        toc.append(f'<li><a href="{href}#entry">{label}</a></li>')
        pages.append(f'<li><a href="{href}#entry">v</a></li>')
    for index, (path, mime, content) in enumerate(extra):
        manifest.append(f'<item id="asset{index}" href="{path}" media-type="{mime}"/>')
        members.append(("OPS/" + path, content))
    manifest.append('<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>')
    rendering = (
        '<meta property="rendition:layout">pre-paginated</meta>'
        '<meta property="rendition:flow">scrolled-continuous</meta>'
        if fixed else ""
    )
    package = ('<package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">'
               f"<metadata><dc:title>{title}</dc:title><dc:creator>SeaReader Tests</dc:creator>{rendering}</metadata>"
               f'<manifest>{"".join(manifest)}</manifest><spine page-progression-direction="rtl">'
               + "".join(spine) + "</spine></package>")
    nav = ('<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>'
           f'<nav epub:type="toc"><ol>{"".join(toc)}</ol></nav>'
           f'<nav epub:type="page-list"><ol>{"".join(pages)}</ol></nav></body></html>')
    return generator.archive([
        ("mimetype", "application/epub+zip"),
        ("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>'),
        ("OPS/book.opf", package), ("OPS/nav.xhtml", nav), *members
    ], first_stored=True)


def xhtml(title, body, *, head="", body_attributes=""):
    return ('<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">'
            f"<head><title>{title}</title>{head}</head><body {body_attributes}>{body}</body></html>")


def vertical_book(generator):
    prose = "".join(f"<p>{n:02d} 港の灯台を見ながら、書斎で潮汐の記録を読みました。</p>" for n in range(1, 60))
    one = xhtml(
        "Right columns",
        '<h1 id="entry">縦書き右編</h1><p id="ruby">始点<ruby>潮汐<rt>ちょうせき</rt></ruby>'
        '<span class="tcy">12</span>時。<a href="chapter-2.xhtml#end">横書きへ</a>'
        '<a epub:type="noteref" href="notes.xhtml#tide">脚注一</a></p>' + prose,
        head='<link href="chapters.css" type="text/css" rel="stylesheet"/>',
        body_attributes='class="right-columns"',
    )
    two = xhtml(
        "Horizontal",
        '<h1 id="entry">横書き中編</h1><p>Horizontal source marker.</p>'
        '<p id="end">Horizontal final target.</p>',
        head='<link href="chapters.css" type="text/css" rel="stylesheet"/>',
        body_attributes='class="horizontal"',
    )
    three = xhtml(
        "Left columns",
        '<h1 id="entry">縦書き左編</h1><p>最後の章。</p>' + prose,
        body_attributes='style="writing-mode:vertical-lr"',
    )
    extras = [
        ("chapters.css", "text/css", '@import url("direction.css"); span.tcy { -epub-text-combine: horizontal; }'),
        ("direction.css", "text/css", '/* writing-mode: horizontal-tb */ body.right-columns { -epub-writing-mode: vertical-rl; }'
                                      'body.horizontal { writing-mode:horizontal-tb; }'),
        ("notes.xhtml", "application/xhtml+xml", xhtml("Notes", '<aside id="tide" epub:type="footnote">潮汐観測脚注。'
                                                              '<a role="doc-backlink" href="chapter-1.xhtml">戻る</a></aside>')),
    ]
    return make_epub(generator, [("右起", one), ("横排", two), ("左起", three)], "潮汐横竖排", extra=extras)


def fixed_book(generator):
    first = xhtml("First chart", '<h1 id="entry">First fixed chart</h1><p><a href="chapter-2.xhtml#entry">Cross-page link</a>'
                                  '<a epub:type="noteref" href="#note">Open chart note</a></p>'
                                  '<aside id="note" epub:type="footnote">The chart uses the older scale.</aside>',
                  head='<meta name="viewport" content="width=600,height=800"/>')
    second = xhtml("Second chart", '<h1 id="entry">Second fixed chart</h1><p>Second original page marker.</p>',
                   head='<meta name="viewport" content="width=800,height=600"/>')
    return make_epub(generator, [("固定稿一", first), ("固定稿二", second)], "固定原稿", fixed=True)


def scanning_pdf(generator):
    png = generator.comic_page(1, "LANTERN ON", (45, 108, 106))
    pos = 8
    data = bytearray()
    while pos < len(png):
        count, kind = struct.unpack_from(">I4s", png, pos)
        block = png[pos + 8:pos + 8 + count]
        if kind == b"IHDR":
            width, height = struct.unpack_from(">II", block)
        elif kind == b"IDAT":
            data.extend(block)
        pos += count + 12
    # Convert the already compressed PNG rows into PDF image data with explicit PNG predictor.
    raw_rows = zlib.decompress(data)
    stream = zlib.compress(raw_rows)
    drawing = b"q %d 0 0 %d 0 0 cm /Im0 Do Q" % (width, height)
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>" %
        (width, height),
        (b"<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 "
         b"/Filter /FlateDecode /DecodeParms << /Predictor 15 /Colors 3 /BitsPerComponent 8 /Columns %d >> /Length %d >>\nstream\n") %
        (width, height, width, len(stream)) + stream + b"\nendstream",
        b"<< /Length %d >>\nstream\n" % len(drawing) + drawing + b"\nendstream",
    ]
    pdf = bytearray(b"%PDF-1.4\n")
    positions = []
    for index, obj in enumerate(objects, start=1):
        positions.append(len(pdf))
        pdf += b"%d 0 obj\n" % index + obj + b"\nendobj\n"
    xref = len(pdf)
    pdf += b"xref\n0 %d\n0000000000 65535 f \n" % (len(positions) + 1)
    for position in positions:
        pdf += b"%010d 00000 n \n" % position
    pdf += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(positions) + 1, xref)
    return bytes(pdf)


def large_txt(one_line: bool):
    size = 14 * 1024 * 1024
    lead = b"Chapter 1: The Lighthouse" + (b" " if one_line else b"\r\n")
    sentence = b"Harbor opening marker. Waves push the ferry gently toward the old stone landing."
    sentence += b" " if one_line else b"\r\n"
    tail = (b" " if one_line else b"\r\n") + b"Unique ending marker."
    repeat, rest = divmod(size - len(lead) - len(tail), len(sentence))
    return lead + sentence * repeat + sentence[:rest] + tail


def generate(destination: Path):
    document = windows_generator()
    destination.mkdir(parents=True, exist_ok=True)
    cases = {
        "large-wrapped-14mib.txt": large_txt(one_line=False),
        "large-single-line-14mib.txt": large_txt(one_line=True),
        "encoding-utf8-bom.txt": "第一章 样例\r\n锚点仍在原文。".encode("utf-8-sig"),
        "encoding-utf16le.txt": b"\xff\xfe" + "第一章 样例\r\n锚点仍在原文。".encode("utf-16-le"),
        "encoding-utf16be.txt": b"\xfe\xff" + "第一章 样例\r\n锚点仍在原文。".encode("utf-16-be"),
        "encoding-utf32le.txt": b"\xff\xfe\x00\x00" + "第一章 样例\r\n锚点仍在原文。".encode("utf-32-le"),
        "encoding-utf32be.txt": b"\x00\x00\xfe\xff" + "第一章 样例\r\n锚点仍在原文。".encode("utf-32-be"),
        "encoding-gb18030.txt": "第一章 样例\r\n锚点仍在原文。".encode("gb18030"),
        "encoding-big5.txt": "第一章 臺灣港灣的圖書館。\r\n第二章仍讀到原文。".encode("big5"),
        "encoding-big5-short.txt": "臺灣圖書館舊藏書目。".encode("big5"),
        "encoding-big5-hkscs.txt": "香港𨋢內可見邨字。".encode("big5hkscs"),
        "encoding-windows1252.txt": "Chapter 1: Café\r\nRésumé and façade.".encode("cp1252"),
        "encoding-euc-kr.txt": "항구의 오래된 도서관.".encode("euc_kr"),
        "encoding-windows1256.txt": "خاتمة سجل الميناء SeaReader B12.".encode("cp1256"),
        "encoding-shiftjis.txt": "第１話 サンプル\r\n港で手紙を読む。".encode("shift_jis"),
        "mixed-vertical.epub": vertical_book(document),
        "mobile-measured-vertical-rtl.epub": document.measured_vertical_epub("rtl"),
        "mobile-measured-vertical-ltr.epub": document.measured_vertical_epub("ltr"),
        "mobile-authored-flow-horizontal.epub": document.authored_flow_epub(),
        "mobile-authored-flow-vertical.epub": document.authored_flow_epub(vertical=True),
        "fixed-links-and-printed-pages.epub": fixed_book(document),
        "scanned-harbor.pdf": scanning_pdf(document),
        "unsupported-archive.zip": document.archive([("data.bin", bytes(range(32)))]),
        "damaged-kindle.mobi": b"\x00" * 60 + b"BOOKMOBI" + b"\x00" * 10,
    }
    azw = destination / "kindle-ncx.azw"
    if azw.is_file():
        data = azw.read_bytes()
        cases["kindle-ncx.prc"] = data
        record = int.from_bytes(data[78:82], "big")
        protected = bytearray(data)
        protected[record + 12:record + 14] = b"\x00\x02"
        cases["kindle-protected-header.mobi"] = bytes(protected)
    for name, data in cases.items():
        document.write_fixture(destination / name, data)
    filenames = sorted(path.name for path in destination.iterdir() if path.is_file() and path.name != "SHA256SUMS.txt")
    lines = [f"{hashlib.sha256((destination / name).read_bytes()).hexdigest()}  {name}\n" for name in filenames]
    document.write_fixture(destination / "SHA256SUMS.txt", "".join(lines).encode())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    generate(parser.parse_args().destination)
