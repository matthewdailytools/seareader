"""Generate original multilingual reader samples and their expected markers."""

import argparse
from dataclasses import asdict, dataclass, replace
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.sax.saxutils import escape
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo


@dataclass(frozen=True)
class Sample:
    name: str
    language: str
    title: str
    headings: tuple[str, str]
    first: str
    second: str
    last: str
    body: str
    encoding: str = "utf-8"
    epub_writing: str = "horizontal-tb"
    page_progression: str = "ltr"
    paragraph_direction: str = "ltr"


SAMPLES = (
    Sample("zh-hans", "zh-Hans", "港湾札记", ("第一章 晨雾", "第二章 归帆"),
           "简体中文阅读起点。", "第二章的钟声响了。", "简体中文阅读终点。",
           "清晨的雾散去，图书馆管理员沿着小路回到港口。她打开书页，记录海边今天的风向。"),
    Sample("en", "en", "Harbor Reading Log", ("Chapter 1: Low Tide", "Chapter 2: The Lantern"),
           "English opening marker.", "The lantern chapter begins here.", "English closing marker.",
           "The harbor master writes down the wind direction. Sailors read the notes before the fog reaches the pier."),
    Sample("ko", "ko", "항구 독서 기록", ("제1장 새벽 안개", "제2장 돌아오는 배"),
           "한국어 읽기 시작 표식.", "두 번째 장의 첫 문장.", "한국어 읽기 끝 표식.",
           "아침 안개가 걷히자 작은 배가 항구로 돌아왔다. 도서관에서 빌린 책을 펴고 오늘의 바람을 기록했다."),
    Sample("zh-hant-big5", "zh-Hant", "港灣閱讀紀錄", ("第一章 晨霧", "第二章 歸帆"),
           "繁體中文舊編碼起點。", "第二章的鐘聲響了。", "繁體中文舊編碼終點。",
           "清晨的霧散去，圖書館管理員沿著小路回到港口。她打開書頁，寫下海邊今天的風向。", encoding="big5"),
    Sample("ja-vertical", "ja", "港の縦書き日誌", ("第一章 朝の霧", "第二章 夜の灯"),
           "日本語の読み始め。", "第二章の最初の行。", "日本語の読み終わり。",
           "海の向こうで灯台が光った。船を待つあいだ、手帳に潮汐と2026年の観測記録を書き残した。",
           epub_writing="vertical-rl", page_progression="rtl"),
    Sample("ar-rtl", "ar", "يوميات الميناء", ("الفصل الأول: ضباب الصباح", "الفصل الثاني: مصباح المساء"),
           "فاتحة الميناء الهادئ.", "هنا يبدأ الفصل الثاني.", "خاتمة سجل الميناء.",
           "عندما انقشع الضباب، عاد القارب إلى الميناء. كتب البحار السلام عليكم في سجل (SeaReader B12)، ثم قرأ الصفحة ٤٢.",
           page_progression="rtl", paragraph_direction="rtl"),
)


def paragraphs(sample: Sample, chapter: int) -> list[str]:
    marker = sample.first if chapter == 1 else sample.second
    body = [f"{sample.body} [{chapter}-{index:02d}]" for index in range(1, 37)]
    return [marker, *body, *([sample.last] if chapter == 2 else [])]


def xhtml(title: str, body: str, sample: Sample, stylesheet: bool = True) -> str:
    style = '<link rel="stylesheet" href="layout.css"/>' if stylesheet else ""
    return ('<?xml version="1.0" encoding="UTF-8"?>'
            '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" '
            f'xml:lang="{sample.language}" lang="{sample.language}" dir="{sample.paragraph_direction}">'
            f'<head><title>{escape(title)}</title>{style}</head><body>{body}</body></html>')


def epub_entries(sample: Sample) -> dict[str, str]:
    container = ('<?xml version="1.0" encoding="UTF-8"?>'
                 '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
                 '<rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/>'
                 '</rootfiles></container>')
    package = ('<?xml version="1.0" encoding="UTF-8"?>'
               '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">'
               '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
               f'<dc:identifier id="uid">urn:seareader:test:multilingual:{sample.name}</dc:identifier>'
               f'<dc:title>{escape(sample.title)}</dc:title><dc:language>{sample.language}</dc:language>'
               '<meta property="dcterms:modified">2026-12-06T00:00:00Z</meta></metadata><manifest>'
               '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
               '<item id="css" href="layout.css" media-type="text/css"/>'
               '<item id="c1" href="chapter-1.xhtml" media-type="application/xhtml+xml"/>'
               '<item id="c2" href="chapter-2.xhtml" media-type="application/xhtml+xml"/>'
               f'</manifest><spine page-progression-direction="{sample.page_progression}">'
               '<itemref idref="c1"/><itemref idref="c2"/></spine></package>')
    toc = ''.join(f'<li><a href="chapter-{index}.xhtml#opening">{escape(title)}</a></li>'
                  for index, title in enumerate(sample.headings, 1))
    nav = f'<nav epub:type="toc"><ol>{toc}</ol></nav>'
    nav += ('<nav epub:type="page-list"><ol><li><a href="chapter-1.xhtml#opening">12</a></li>'
            '<li><a href="chapter-2.xhtml#opening">23</a></li></ol></nav>')
    entries = {
        "mimetype": "application/epub+zip",
        "META-INF/container.xml": container,
        "EPUB/package.opf": package,
        "EPUB/layout.css": (f'body {{ direction: {sample.paragraph_direction}; writing-mode: {sample.epub_writing}; '
                            f'-epub-writing-mode: {sample.epub_writing}; }} '
                            '.upright { text-combine-upright: all; -epub-text-combine: horizontal; }'),
        "EPUB/nav.xhtml": xhtml("Contents", nav, sample, stylesheet=False),
    }
    for index, heading in enumerate(sample.headings, 1):
        body = f'<h1 id="opening">{escape(heading)}</h1>'
        for paragraph in paragraphs(sample, index):
            content = escape(paragraph)
            if sample.epub_writing.startswith("vertical-"):
                content = content.replace("潮汐", "<ruby>潮汐<rt>ちょうせき</rt></ruby>")
                content = content.replace("2026", '<span class="upright">2026</span>')
            body += f"<p>{content}</p>"
        entries[f"EPUB/chapter-{index}.xhtml"] = xhtml(heading, body, sample)
    return entries


def write_epub(target: Path, sample: Sample, *, horizontal_chapter: int | None = None) -> None:
    with ZipFile(target / f"{sample.name}.epub", "w") as book:
        entries = epub_entries(sample)
        if horizontal_chapter is not None:
            entries["EPUB/package.opf"] = entries["EPUB/package.opf"].replace(
                f' page-progression-direction="{sample.page_progression}"', "", 1)
            content = "".join(f"<p>{escape(text)}</p>" for text in paragraphs(sample, horizontal_chapter))
            if horizontal_chapter == 2:
                content = content.replace("<p>", '<p id="opening">', 1)
            entries[f"EPUB/chapter-{horizontal_chapter}.xhtml"] = xhtml(
                sample.headings[horizontal_chapter - 1], content, sample, stylesheet=False)
        for name, content in entries.items():
            info = ZipInfo(name, date_time=(2026, 12, 6, 0, 0, 0))
            compression = ZIP_STORED if name == "mimetype" else ZIP_DEFLATED
            book.writestr(info, content.encode("utf-8"), compress_type=compression)


def write_base_fixtures(target: Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for sample in SAMPLES:
        contents = "\n\n".join("\n\n".join([heading, *paragraphs(sample, chapter)])
                                for chapter, heading in enumerate(sample.headings, 1)) + "\n"
        (target / f"{sample.name}.txt").write_bytes(contents.encode(sample.encoding))
        write_epub(target, sample)
    (target / "manifest.json").write_text(json.dumps([asdict(sample) for sample in SAMPLES], ensure_ascii=False, indent=2) + "\n",
                                          encoding="utf-8")


def write_device_archive(output: Path, *, mixed_share: bool = False) -> None:
    archive_bytes = BytesIO()
    with TemporaryDirectory(prefix="seareader-device-books-") as directory:
        target = Path(directory)
        write_base_fixtures(target)
        if mixed_share:
            (target / "mixed-share").mkdir()
            for name in ("zh-hant-big5.txt", "ja-vertical.epub", "ar-rtl.epub"):
                (target / "mixed-share" / name).write_bytes((target / name).read_bytes())
            (target / "mixed-share" / "renamed-big5.txt").write_bytes((target / "zh-hant-big5.txt").read_bytes())
            # A truncated local ZIP header fails EPUB parsing without a misleading file extension.
            (target / "mixed-share" / "truncated.epub").write_bytes(b"PK\x03\x04")
        checksums = []
        with ZipFile(archive_bytes, "w") as archive:
            for book in sorted(target.rglob("*")):
                if not book.is_file() or book.name == "manifest.json":
                    continue
                data = book.read_bytes()
                name = book.relative_to(target).as_posix()
                checksums.append(f"{sha256(data).hexdigest()}  {name}\n")
                archive.writestr(ZipInfo(name), data, compress_type=ZIP_DEFLATED)
            archive.writestr(ZipInfo("manifest.json"), (target / "manifest.json").read_bytes(), compress_type=ZIP_DEFLATED)
            archive.writestr(ZipInfo("SHA256SUMS"), "".join(checksums).encode("ascii"), compress_type=ZIP_DEFLATED)
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("xb") as stream:
        stream.write(archive_bytes.getbuffer())


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="Fixture directory, or a new ZIP path with --device-archive")
    parser.add_argument("--device-archive", action="store_true", help="Write the twelve device samples and their checksums to a ZIP")
    parser.add_argument("--mixed-share", action="store_true", help="Add a five-attachment system share batch to the device ZIP")
    parser.add_argument("--mixed-default-direction", action="store_true", help="Add an EPUB with horizontal and vertical chapters and an implicit spine direction")
    parser.add_argument("--direction-variants", action="store_true", help="Add Japanese EPUBs with LTR spines")
    parser.add_argument("--mixed-vertical-first", action="store_true", help="Add the implicit-direction EPUB with a vertical first chapter")
    args = parser.parse_args()
    target = args.output
    if args.mixed_share and not args.device_archive:
        parser.error("--mixed-share requires --device-archive")
    if args.device_archive:
        if args.direction_variants or args.mixed_default_direction or args.mixed_vertical_first:
            parser.error("--device-archive includes only the twelve standard samples")
        if target.exists():
            parser.error(f"Archive already exists: {target}")
        write_device_archive(target, mixed_share=args.mixed_share)
        return
    write_base_fixtures(target)
    if args.direction_variants:
        japanese = next(sample for sample in SAMPLES if sample.name == "ja-vertical")
        variants = [
            replace(japanese, name=f"ja-{writing}-ltr", title=f"港の縦書き日誌 ({writing})",
                    epub_writing=writing, page_progression="ltr")
            for writing in ("vertical-lr", "vertical-rl")
        ]
        for variant in variants:
            write_epub(target, variant)
        (target / "direction-manifest.json").write_text(
            json.dumps([asdict(variant) for variant in variants], ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    if args.mixed_default_direction:
        japanese = next(sample for sample in SAMPLES if sample.name == "ja-vertical")
        write_epub(target, replace(japanese, name="ja-mixed-default", title="港の章方向日誌"),
                   horizontal_chapter=1)
    if args.mixed_vertical_first:
        japanese = next(sample for sample in SAMPLES if sample.name == "ja-vertical")
        write_epub(target, replace(japanese, name="ja-mixed-vertical-first", title="港の縦横日誌"), horizontal_chapter=2)


if __name__ == "__main__":
    main()
