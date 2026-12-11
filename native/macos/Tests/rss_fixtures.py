import argparse
import functools
import http.server
import pathlib
import struct
import xml.etree.ElementTree as ET
import zipfile
import zlib

args = argparse.ArgumentParser(description="Generate SeaReader book fixtures and serve them over loopback HTTP.")
args.add_argument("directory", type=pathlib.Path, help="dedicated directory for generated test files")
args.add_argument("--port", type=int, default=0, help="loopback port, or 0 to allocate one")
options = args.parse_args()
root = options.directory
root.mkdir(parents=True, exist_ok=True)
(root / "plain.txt").write_text("海岸测试\n\nShoreline chapter", encoding="utf-8")
(root / "site.html").write_text("<!DOCTYPE html><html><head><title>HTML 测试</title></head><body><h1>HTML</h1><p>正文</p></body></html>", encoding="utf-8")
(root / "site.xhtml").write_text('<html xmlns="http://www.w3.org/1999/xhtml"><head><title>XHTML</title></head><body><p>独立搜索词</p></body></html>', encoding="utf-8")
story = '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0"><description><title-info><book-title>故事</book-title></title-info></description><body><section><title><p>章节</p></title><p>海岸正文</p></section></body></FictionBook>'
(root / "story.fb2").write_text(story, encoding="utf-8")
with zipfile.ZipFile(root / "story.fb2.zip", "w", zipfile.ZIP_DEFLATED) as book:
    book.writestr("inside.fb2", story.replace("故事", "压缩版"))
with zipfile.ZipFile(root / "text.docx", "w", zipfile.ZIP_DEFLATED) as book:
    book.writestr("[Content_Types].xml", "<Types/>")
    book.writestr("word/document.xml", '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>海岸 DOCX</w:t></w:r></w:p></w:body></w:document>')
with zipfile.ZipFile(root / "book.odt", "w", zipfile.ZIP_DEFLATED) as book:
    book.writestr("mimetype", "application/vnd.oasis.opendocument.text")
    book.writestr("meta.xml", '<office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/"><office:meta><dc:title>开放潮汐</dc:title><dc:creator>测试 ODT 作者</dc:creator></office:meta></office:document-meta>')
    book.writestr("content.xml", '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><office:body><office:text><text:h>第一节</text:h><text:p>甲<text:s text:c="2"/>乙<text:tab/>丙</text:p></office:text></office:body></office:document-content>')

def png(width, color):
    def chunk(kind, payload):
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, 2, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress((b"\x00" + bytes(color) * width) * 2)) + chunk(b"IEND", b""))

with zipfile.ZipFile(root / "panels.cbz", "w", zipfile.ZIP_DEFLATED) as book:
    book.writestr("plates/10.png", png(10, [70, 40, 10]))
    book.writestr("plates/2.png", png(2, [10, 40, 70]))
    book.writestr("__MACOSX/._excluded.png", b"synthetic Finder sidecar")

epub_chapters = [
    ("第一章 灯塔来信", "Shoreline keyword. 海边来了一封灯塔寄来的信。"),
    ("第二章 潮汐渡口", "Harbour navigation marker. 潮水退去，渡船靠岸。"),
    ("第三章 返航手记", "Homeward return marker. 船员把航线记在手记里。"),
]
epub_title = "潮汐航记 · RSS EPUB"
xhtml_start = '<html xmlns="http://www.w3.org/1999/xhtml">'
epub_package_start = '<package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">'

with zipfile.ZipFile(root / "valid.epub", "w", zipfile.ZIP_DEFLATED) as book:
    book.writestr("mimetype", "application/epub+zip", compress_type=zipfile.ZIP_STORED)
    book.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>')
    manifest, spine, outline = [], [], []
    for index, (title, text) in enumerate(epub_chapters, start=1):
        page = f"chapter{index}.xhtml"
        identifier = f"chapter{index}"
        manifest.append(f'<item id="{identifier}" href="{page}" media-type="application/xhtml+xml"/>')
        spine.append(f'<itemref idref="{identifier}"/>')
        outline.append(f'<li><a href="{page}#first">{title}</a></li>')
        paragraphs = "".join(
            f"<p>{index}-{number:02d} 海湾的渔船摇着桅杆，潮线缓慢移向石墙。甲板上的人把航标、天气和水深记在当天的观察簿里。</p>"
            for number in range(1, 19)
        )
        book.writestr(
            "OPS/" + page,
            xhtml_start + f'<head><title>{title}</title></head><body><h1 id="first">{title}</h1><p>{text}</p>'
            + paragraphs + "</body></html>",
        )
    manifest.append('<item id="n" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>')
    book.writestr(
        "OPS/book.opf",
        epub_package_start + f'<metadata><dc:title>{epub_title}</dc:title><dc:creator>海边作者</dc:creator></metadata>'
        + "<manifest>" + "".join(manifest) + "</manifest><spine>" + "".join(spine) + "</spine></package>",
    )
    book.writestr(
        "OPS/nav.xhtml",
        '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>'
        + '<nav epub:type="toc"><ol>' + "".join(outline) + '</ol></nav>'
        + '<nav epub:type="page-list"><ol><li><a href="chapter1.xhtml#first">v</a></li></ol></nav></body></html>',
    )

with zipfile.ZipFile(root / "fixed.epub", "w", zipfile.ZIP_DEFLATED) as book:
    book.writestr("mimetype", "application/epub+zip", compress_type=zipfile.ZIP_STORED)
    book.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>')
    book.writestr(
        "OPS/book.opf",
        epub_package_start + '<metadata><dc:title>潮图 · 固定版式 EPUB</dc:title><dc:creator>海边作者</dc:creator>'
        + '<meta property="rendition:layout">pre-paginated</meta></metadata><manifest>'
        + '<item id="p" href="page.xhtml" media-type="application/xhtml+xml"/></manifest>'
        + '<spine page-progression-direction="rtl"><itemref idref="p"/></spine></package>',
    )
    book.writestr(
        "OPS/page.xhtml",
        xhtml_start + '<head><title>固定潮图</title><meta name="viewport" content="width=800,height=600"/></head>'
        + '<body><h1 id="first">Fixed layout keyword.</h1><p>Fixed coastal chart.</p></body></html>',
    )


def write_pdf(path):
    page = b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] /Resources << /Font << /F1 7 0 R >> >> /Contents %d 0 R >>"
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
        page % 5,
        page % 6,
    ]
    for text in (b"PDF Coastline First Page", b"PDF Coastline Second Page"):
        body = b"BT /F1 12 Tf 18 240 Td (" + text + b") Tj ET"
        objects.append(b"<< /Length %d >>\nstream\n" % len(body) + body + b"\nendstream")
    objects.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    pdf = bytearray(b"%PDF-1.4\n")
    positions = []
    for index, obj in enumerate(objects, start=1):
        positions.append(len(pdf))
        pdf.extend(b"%d 0 obj\n" % index + obj + b"\nendobj\n")
    xref = len(pdf)
    pdf.extend(b"xref\n0 %d\n0000000000 65535 f \n" % (len(positions) + 1))
    for position in positions:
        pdf.extend(b"%010d 00000 n \n" % position)
    pdf.extend(b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(positions) + 1, xref))
    path.write_bytes(pdf)


write_pdf(root / "text.pdf")
books = [
    (epub_title, "valid.epub", "application/epub+zip"),
    ("潮图 · 固定版式 EPUB", "fixed.epub", "application/epub+zip"),
    ("潮线 · TXT", "plain.txt", "text/plain"),
    ("测站记录 · PDF", "text.pdf", "application/pdf"),
    ("海岸故事 · FB2", "story.fb2", "application/x-fictionbook+xml"),
    ("海岸故事 · FB2.ZIP", "story.fb2.zip", "application/zip"),
    ("海岸网页 · HTML", "site.html", "text/html"),
    ("独立航标 · XHTML", "site.xhtml", "application/xhtml+xml"),
    ("潮线笔记 · DOCX", "text.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"),
    ("开放潮汐 · ODT", "book.odt", "application/vnd.oasis.opendocument.text"),
    ("海岸画册 · CBZ", "panels.cbz", "application/vnd.comicbook+zip"),
]
rss = ET.Element("rss", version="2.0")
channel = ET.SubElement(rss, "channel")
ET.SubElement(channel, "title").text = "SeaReader 多格式验收书源"
for title, filename, mime in books:
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = title
    ET.SubElement(item, "enclosure", url=filename, type=mime, length=str((root / filename).stat().st_size))
ET.ElementTree(rss).write(root / "multi-format.xml", encoding="utf-8", xml_declaration=True)
# Keep series cases outside the 11-format feed so the latter retains one enclosure per format variant.
series_root = root / "series"
series_root.mkdir(exist_ok=True)
series_books = [
    ("harbor-10.epub", "港口来信 第10卷", "Ada East", "urn:seareader:harbor", "10"),
    ("harbor-alt-2.epub", "另一套港口来信 第2卷", "Zara West", "urn:seareader:harbor-alt", "2"),
    ("harbor-2.epub", "港口来信 第2卷", "Ada East", "urn:seareader:harbor", "2"),
    ("harbor-1.epub", "港口来信 第1卷", "Ada East", "urn:seareader:harbor", "01"),
    ("harbor-alt-1.epub", "另一套港口来信 第1卷", "Zara West", "urn:seareader:harbor-alt", "1"),
    ("calibre-110.epub", "Calibre 卷 1.100", "L. Lee", None, "1.100"),
    ("calibre-102.epub", "Calibre 卷 1.02", "L. Lee", None, "1.02"),
    ("standalone.epub", "独立出版物", "Other Author", None, None),
    ("hierarchy.epub", "EPUB 卷 01.002.003", "L. Lee", "urn:seareader:hierarchy", "01.002.003"),
    ("conflict.epub", "同书卷号冲突", "L. Lee", "urn:seareader:conflict", "2"),
]
for filename, title, author, identifier, position in series_books:
    # A non-series EPUB collection must not leak into the Series shelf.
    metadata = '<meta property="belongs-to-collection" id="set">出版丛刊</meta>'
    metadata += '<meta refines="#set" property="collection-type">set</meta>'
    if identifier:
        metadata += (
            '<meta property="belongs-to-collection" id="main">港口来信</meta>'
            '<meta refines="#main" property="collection-type">series</meta>'
            f'<meta refines="#main" property="dcterms:identifier">{identifier}</meta>'
            f'<meta refines="#main" property="group-position">{position}</meta>'
            '<meta name="calibre:series" content="不应采用的后备系列"/>'
        )
        if filename == "conflict.epub":
            metadata += (
                '<meta property="belongs-to-collection" id="duplicate">港口来信</meta>'
                '<meta refines="#duplicate" property="collection-type">series</meta>'
                '<meta refines="#duplicate" property="dcterms:identifier">urn:seareader:conflict</meta>'
                '<meta refines="#duplicate" property="group-position">3</meta>'
            )
    elif position:
        metadata += '<meta name="calibre:series" content="潮线书系"/>'
        metadata += f'<meta name="calibre:series_index" content="{position}"/>'
    with zipfile.ZipFile(series_root / filename, "w", zipfile.ZIP_DEFLATED) as book:
        book.writestr("mimetype", "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        book.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>')
        book.writestr(
            "OPS/book.opf",
            epub_package_start + f"<metadata><dc:title>{title}</dc:title><dc:creator>{author}</dc:creator>{metadata}</metadata>"
            + '<manifest><item id="p" href="page.xhtml" media-type="application/xhtml+xml"/></manifest>'
            + '<spine><itemref idref="p"/></spine></package>',
        )
        book.writestr("OPS/page.xhtml", xhtml_start + f"<head><title>{title}</title></head><body><h1>{title}</h1><p>系列原文。</p></body></html>")

series_rss = ET.Element("rss", version="2.0")
series_channel = ET.SubElement(series_rss, "channel")
ET.SubElement(series_channel, "title").text = "SeaReader 系列验收书源"
for filename, title, *_ in series_books:
    item = ET.SubElement(series_channel, "item")
    ET.SubElement(item, "title").text = title
    ET.SubElement(item, "enclosure", url="series/" + filename, type="application/epub+zip",
                  length=str((series_root / filename).stat().st_size))
ET.ElementTree(series_rss).write(root / "series.xml", encoding="utf-8", xml_declaration=True)
(root / "rss.xml").write_text('<rss version="2.0"><channel><title>本地 RSS</title><item><title>下载测试</title><enclosure url="download.txt" type="text/plain"/></item></channel></rss>', encoding="utf-8")
(root / "opds.xml").write_text('<feed xmlns="http://www.w3.org/2005/Atom"><title>本地 OPDS</title><link rel="next" href="opds2.xml"/><entry><title>海边 EPUB</title><link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="valid.epub"/></entry></feed>', encoding="utf-8")


(root / "opds2.xml").write_text('<feed xmlns="http://www.w3.org/2005/Atom"><title>第二页</title><entry><title>目录</title><link type="application/atom+xml" href="opds.xml"/></entry></feed>', encoding="utf-8")

catalog_title = "舊藏目錄"
catalog_book = "潮汐筆記"
wire_catalog = (
    '<rss version="2.0"><channel><title>' + catalog_title + '</title><item><title>' + catalog_book
    + '</title><enclosure url="big5-catalog.txt" type="text/plain"/></item></channel></rss>'
)
(root / "big5-catalog.txt").write_bytes("潮汐筆記\n\n船繫在渡口，繁體中文舊編碼。\n".encode("big5"))
encoded_catalogs = {
    "/big5-catalog.xml": (wire_catalog.encode("big5"), r'application/rss+xml; comment="shelf; charset=utf-8"; charset="Bi\g5"'),
    "/http-charset.xml": (('<?xml version="1.0" encoding="UTF-8"?>' + wire_catalog).encode("big5"),
                          "application/rss+xml; charset=big5"),
    "/utf8-bom.xml": (b"\xef\xbb\xbf" + ('<?xml version="1.0" encoding="Big5"?>' + wire_catalog).encode(),
                      "application/rss+xml; charset=big5"),
    "/unknown-charset.xml": (('<?xml version="1.0" encoding="UTF-8"?>' + wire_catalog).encode(),
                             "application/rss+xml; charset=unknown-charset"),
}


class FixtureHandler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path in encoded_catalogs:
            body, content_type = encoded_catalogs[self.path]
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        sizes = {"/oversize.txt": 512 * 1024 * 1024 + 1, "/interrupted.txt": 4096, "/slow.txt": 4096}
        if self.path not in sizes:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Length", str(sizes[self.path]))
        self.end_headers()
        if self.path == "/slow.txt":
            import time
            time.sleep(2)
        self.wfile.write(b"unfinished")
        self.close_connection = True


    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        **{pathlib.Path(name).suffix: mime for _, name, mime in books},
        ".xml": "application/rss+xml",
    }


handler = functools.partial(FixtureHandler, directory=root)
with http.server.ThreadingHTTPServer(("127.0.0.1", options.port), handler) as server:
    port = server.server_port
    (root / "port").write_text(str(port), encoding="ascii")
    print(f"SeaReader 媒体测试书源 http://127.0.0.1:{port}/multi-format.xml", flush=True)
    server.serve_forever()
