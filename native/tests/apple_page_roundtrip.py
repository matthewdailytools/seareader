"""Compare accessibility snapshots from the Apple reader with the original fixtures."""

import json
import re
from xml.etree import ElementTree
from zipfile import ZipFile


def source_text(path, encoding, *, include_ruby=True):
    if path.suffix == ".txt":
        return path.read_text(encoding=encoding)
    paragraphs = []
    with ZipFile(path) as archive:
        for chapter in (1, 2):
            root = ElementTree.fromstring(archive.read(f"EPUB/chapter-{chapter}.xhtml"))
            for body in root.findall("{*}body"):
                # WebKit exposes the ruby base followed by its pronunciation.
                # Only exclude hints when comparing EPUB fixture content to the plain TXT.
                if not include_ruby:
                    for rt in body.iterfind(".//{*}rt"):
                        rt.text = ""
                paragraphs.extend("".join(block.itertext()) for block in body)
    return "\n".join(paragraphs)


def check_book(visits, source, total, turns, facing, *, plain_text=False):
    if total < 2 or turns < 2 or turns % 2 or len(visits) != turns + 1:
        raise ValueError("Incomplete forward or backward traversal")
    forward = visits[:turns // 2 + 1]
    if visits[len(forward):] != forward[-2::-1]:
        raise ValueError("Return visits differ from the corresponding forward visits")
    page = 1
    offset = 0
    # UIKit exposes lines and WebKit exposes runs. Both can drop whitespace at boundaries.
    source = source.strip()
    for visit in forward:
        leaves = visit["leaves"]
        if (visit["first"] != page or visit["last"] != page + len(leaves) - 1
                or visit["total"] != total or not 1 <= len(leaves) <= (2 if facing else 1)):
            raise ValueError(f"Unexpected page range at {page}/{total}")
        # TXT has no authored spread breaks. EPUB may end a chapter on a single leaf.
        if facing and plain_text and len(leaves) != min(2, total - page + 1):
            raise ValueError(f"Unpaired TXT page {page}/{total}")
        for leaf in leaves:
            if not isinstance(leaf, list) or not all(isinstance(part, str) for part in leaf):
                raise ValueError(f"Malformed page {page}")
            start = offset
            for line in (line for fragment in leaf for line in fragment.splitlines()):
                text = line.strip()
                if not text:
                    continue
                while offset < len(source) and source[offset].isspace():
                    offset += 1
                if not source.startswith(text, offset):
                    raise ValueError(f"Page {page} source offset {offset}: expected {source[offset:offset+32]!r}, "
                                     f"got {text[:32]!r} ({len(text)} characters)")
                offset += len(text)
            if start == offset:
                raise ValueError(f"Empty page {page}")
            page += 1
    if page != total + 1 or offset != len(source) or (facing and all(len(v["leaves"]) == 1 for v in forward)):
        raise ValueError(f"Incomplete coverage: {page-1}/{total} pages, {offset}/{len(source)} characters")


def verify_visits(samples, traces, output, label, *, facing):
    records = re.findall(r"^APPLE_MULTILINGUAL_TRAVERSED (\S+) pages=(\d+) turns=(\d+)$", output, re.M)
    expected = sorted(path.name for path in samples)
    if len(set(expected)) != 12 or sorted(row[0] for row in records) != expected:
        raise RuntimeError(f"{label} expected exactly one traversal per book")
    folder = samples[0].parent
    encodings = {s["name"]: s["encoding"] for s in json.loads((folder / "manifest.json").read_text())}
    failures = []
    for name, total, turns in records:
        path = folder / name
        visits = json.loads((traces / (name + ".json")).read_text())
        try:
            check_book(visits, source_text(path, encodings[path.stem]), int(total), int(turns), facing,
                       plain_text=path.suffix == ".txt")
        except ValueError as error:
            failures.append(f"{name}: {error}")
        else:
            print(f"{label} verified {name} pages={total} turns={turns}", flush=True)
    if failures:
        raise RuntimeError("\n".join(failures))
