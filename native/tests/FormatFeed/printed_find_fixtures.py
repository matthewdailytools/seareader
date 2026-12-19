"""Small native reader fixtures with stable chapter and text destinations."""

from dataclasses import replace
from pathlib import Path

if __package__:
    from .fixtures import archive
    from .multilingual_fixtures import SAMPLES, epub_entries, xhtml
else:
    from fixtures import archive
    from multilingual_fixtures import SAMPLES, epub_entries, xhtml


def _book(folder, name, title, chapters, pages, ncx=(), *, vertical=False, fixed=False):
    language = "ja-vertical" if vertical else "en"
    sample = replace(next(s for s in SAMPLES if s.name == language), name=name, title=title)
    entries = epub_entries(sample)
    package = entries["EPUB/package.opf"]
    if fixed:
        package = package.replace("</metadata>", '<meta property="rendition:layout">pre-paginated</meta>'
                                  '<meta property="rendition:spread">none</meta></metadata>')
    contents = ""
    for number, (heading, body) in enumerate(chapters, 1):
        path = f"chapter-{number}.xhtml"
        if number > 2:
            package = package.replace("</manifest>", f'<item id="c{number}" href="{path}" '
                                      'media-type="application/xhtml+xml"/></manifest>')
            package = package.replace("</spine>", f'<itemref idref="c{number}"/></spine>')
        chapter = xhtml(heading, body, sample)
        if fixed:
            chapter = chapter.replace("</head>", '<meta name="viewport" content="width=480,height=640"/></head>')
        entries[f"EPUB/{path}"] = chapter
        contents += f'<li><a href="{path}">{heading}</a></li>'
    nav = f'<nav epub:type="toc"><ol>{contents}</ol></nav>'
    if pages:
        links = "".join(f'<li><a href="chapter-{target}">{label}</a></li>' for label, target in pages)
        nav += f'<nav epub:type="page-list"><ol>{links}</ol></nav>'
    entries["EPUB/nav.xhtml"] = xhtml("Contents", nav, sample, stylesheet=False)
    if ncx:
        package = package.replace("</manifest>", '<item id="ncx" href="toc.ncx" '
                                  'media-type="application/x-dtbncx+xml"/></manifest>').replace(
                                      "<spine ", '<spine toc="ncx" ')
        points = "".join(f'<navPoint id="c{i}" playOrder="{i}"><navLabel><text>{heading}</text></navLabel>'
                         f'<content src="chapter-{i}.xhtml"/></navPoint>'
                         for i, (heading, _) in enumerate(chapters, 1))
        targets = "".join(f'<pageTarget type="normal" id="p{i}" playOrder="{len(chapters)+i}" value="{i}">'
                          f'<navLabel><text>{label}</text></navLabel><content src="chapter-{target}"/></pageTarget>'
                          for i, (label, target) in enumerate(ncx, 1))
        entries["EPUB/toc.ncx"] = (
            '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">'
            f'<head><meta name="dtb:uid" content="urn:seareader:test:multilingual:{name}"/></head>'
            f'<docTitle><text>{title}</text></docTitle><navMap>{points}</navMap><pageList>'
            f'<navLabel><text>Pages</text></navLabel>{targets}</pageList></ncx>')
    entries["EPUB/package.opf"] = package
    path = folder / f"{name}.epub"
    path.write_bytes(archive(list(entries.items()), first_stored=True))
    return path


def write_continuous_source_fixtures(folder: Path) -> list[Path]:
    """Uniform numbered lines let UI tests locate the offset inside a long text view."""
    folder.mkdir(parents=True, exist_ok=True)
    txt = folder / "Scroll Ledger.txt"
    txt.write_bytes("\n".join(f"T{i:06d}" for i in range(340)).encode())
    epub = _book(folder, "scroll-harbor", "Scroll Harbor", [
        ("First pier", "".join(f"<p>P{i:06d}</p>" for i in range(52))),
        ("Footbridge", "<p>Bridge000</p>"),
        ("Last pier", "".join(f"<p>E{i:06d}</p>" for i in range(155))),
    ], [])
    return [txt, epub]


def _sheet(upper, lower):
    # Both anchors have the same text offset. A text-only jump cannot distinguish them.
    return (f'<div id="upper" style="position:absolute;left:120px;top:96px;width:240px;height:64px;background:{upper}"></div>'
            f'<div id="lower" style="position:absolute;left:120px;top:480px;width:240px;height:64px;background:{lower}"></div>'
            '<p style="position:absolute;top:272px;left:180px">Tide ledger</p>')


def write_printed_find_fixtures(folder: Path) -> list[Path]:
    folder.mkdir(parents=True, exist_ok=True)
    water = ("<p>The waves return to the harbor wall. The wind has turned and the boats gather "
             "in the shelter of the bay.</p>") * 48
    tide = "<p>灯台の光が遠くの波を照らす。港で船を待ちながら、手帳に潮の流れを書き留めた。</p>" * 90
    return [
        _book(folder, "printed-find", "Printed Tide Ledger", [
            ("Harbor", "<h1>2</h1><p>Harbor opening.</p>" + water),
            ("Tide Log", '<h1 id="intro">Tide Log</h1><p id="north">North pier.</p>' + water
             + '<p id="twelve">Twelve sails.</p>' + water),
            ("Tide Log", '<h1 id="intro">Tide Log</h1>' + water + '<p id="south">South pier.</p>'
             + water + '<p id="plate">The illustrated harbor.</p>')],
            [("2", "2.xhtml#north"), ("12", "2.xhtml#twelve"), ("2", "3.xhtml#south"),
             ("i", "2.xhtml#intro"), ("I", "3.xhtml#intro"), ("Plate&#160; A", "3.xhtml#plate"),
             # Visually identical labels at different offsets in the same chapter.
             ("\u1100\u1161\u11a8 か\u3099 Cafe\u0301", "3.xhtml#south"), ("각 が Café", "3.xhtml#plate")],
            ncx=[("2", "2.xhtml#north")]),
        _book(folder, "printed-find-vertical", "Vertical Tide Ledger", [
            ("港", "<p>港の夜。</p>" + tide),
            ("灯台", '<p id="north">北の灯台。</p>' + tide + '<p id="south">南の灯台。</p>' + tide)], [],
            ncx=[("ix", "2.xhtml#north"), ("ix", "2.xhtml#south")], vertical=True),
        _book(folder, "printed-find-fixed", "Fixed Tide Ledger",
              [("Harbor", _sheet("#999999", "#999999")), ("Tide Log", _sheet("#d94535", "#2473cd"))],
              [("ix", "2.xhtml#upper"), ("ix", "2.xhtml#lower")], fixed=True),
    ]
