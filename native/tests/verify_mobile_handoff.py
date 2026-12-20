"""Read-only verification of the current unsigned device handoff, not historical builds."""
from hashlib import sha256
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from FormatFeed.multilingual_fixtures import write_device_archive

ROOT = Path(__file__).resolve().parents[2]
HEADING = "### 真机验收所用的本地候选包"
HEADER = "| 用途 | 本地文件 | SHA-256 |"
LABELS = ("Apple 设备 IPA", "Apple 应用 ZIP", "Android 直接安装候选", "Android 分发候选")


def digest(path):
    result = sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def payload(path, prefix=""):
    with ZipFile(path) as archive:
        names = archive.namelist()
        if not names or len(set(names)) != len(names) or any(not name.startswith(prefix) for name in names):
            raise ValueError(f"Unexpected archive layout: {path}")
        return {name[len(prefix):]: sha256(archive.read(name)).digest() for name in names}


def current_table(document):
    if document.count(HEADING) != 1:
        raise ValueError("Expected one current device handoff section")
    section = re.split(r"^#{1,3} ", document.split(HEADING)[1], maxsplit=1, flags=re.M)[0]
    if section.count(HEADER) != 1:
        raise ValueError("Expected one candidate table")
    rows = section.split(HEADER)[1].strip().split("\n\n")[0].splitlines()[1:]
    result = {}
    for row in rows:
        match = re.fullmatch(r"\| (.+?) \| `([^`]+)` \| `([0-9a-f]{64})` \|", row)
        if not match or match[1] in result:
            raise ValueError(f"Invalid or duplicate candidate row: {row}")
        result[match[1]] = (match[2], match[3])
    if set(result) != set(LABELS):
        raise ValueError("Incomplete candidate table")
    return section, [result[label] for label in LABELS]


def verify_samples(path, mixed):
    with TemporaryDirectory() as temp:
        reference = Path(temp) / "reference.zip"
        write_device_archive(reference, mixed_share=mixed)
        if payload(path) != payload(reference):
            raise ValueError(f"Sample contents or manifest differ: {path}")


def verify(root, document):
    section, entries = current_table(document)
    android = root / "release/android" / "-".join(checksum[:12] for _, checksum in entries[2:])
    files = [root / "release/ios/SeaReader-unsigned.ipa", root / "release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip",
             android / "SeaReader-Android-unsigned.apk", android / "SeaReader-Android-unsigned.aab"]
    for file, (name, expected) in zip(files, entries):
        if name != file.relative_to(root).as_posix():
            raise ValueError(f"Unexpected package path: {name}")
        actual = digest(file)
        if actual != expected:
            raise ValueError(f"SHA256 mismatch for {name}: expected {expected}, computed {actual}")
    manifest = android / "SHA256SUMS"
    if manifest.read_text().splitlines() != [f"{digest}  {Path(name).name}" for name, digest in entries[2:]]:
        raise ValueError("Android publication manifest differs")
    for other in android.parent.glob("*/SHA256SUMS"):
        if (re.fullmatch(r"[0-9a-f]{12}-[0-9a-f]{12}", other.parent.name)
                and not (other.parent / ".keep").exists() and other.stat().st_mtime_ns > manifest.stat().st_mtime_ns):
            raise ValueError(f"Newer Android publication found: {other.parent.name}")
    for file in files[2:]:
        with ZipFile(file) as archive:
            if archive.testzip() or len(archive.namelist()) != len(set(archive.namelist())):
                raise ValueError(f"Damaged or duplicate entries in {file}")
    app = payload(files[0], "Payload/SeaReader.app/")
    if (app != payload(files[1], "SeaReader.app/") or "SeaReader" not in app
            or "PlugIns/SeaReaderShare.appex/SeaReaderShare" not in app):
        raise ValueError("Apple application and extension payloads must match")
    print(f"Matched {len(app)} Apple files and both Android packages ({android.name})")
    for kind in ("multilingual", "mixed-share"):
        name = f"release/device-acceptance/SeaReader-{kind}-device-samples.zip"
        recorded = re.findall(re.escape(f"`{name}`，SHA-256 为 ") + r"`([a-f0-9]{64})`", section)
        if recorded != [digest(root / name)]:
            raise ValueError(f"Missing or incorrect checksum for {name}")
        verify_samples(root / name, kind == "mixed-share")
        print(f"Matched regenerated {kind} files and manifests")


if __name__ == "__main__":
    verify(ROOT, (ROOT / "SeaReader-跨端功能验收.md").read_text())
