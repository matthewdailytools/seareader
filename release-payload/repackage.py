import hashlib
import os
from pathlib import Path
import shutil
import sys
from zipfile import ZIP_DEFLATED, ZipFile


def digest_file(member):
    digest = hashlib.sha256()
    while block := member.read(1024 * 1024):
        digest.update(block)
    return digest.hexdigest().upper()


def main():
    base, output = map(Path, sys.argv[1:])
    payload = Path(__file__).parent
    overlays = {
        "SeaReader.dll": os.environ["DLL_SHA"],
        "SeaReader-Preview.txt": os.environ["NOTICE_SHA"],
    }
    for name, expected in overlays.items():
        with (payload / name).open("rb") as stream:
            if digest_file(stream) != expected.upper():
                raise SystemExit(f"Incorrect payload digest for {name}")

    with ZipFile(base) as original:
        entries = [info for info in original.infolist() if not info.is_dir()]
        names = [info.filename for info in entries]
        if len(names) != int(os.environ["EXPECTED_FILES"]) or len({name.casefold() for name in names}) != len(names):
            raise SystemExit("The base ZIP does not have the expected unique file list")
        if not overlays.keys() <= set(names):
            raise SystemExit("The base ZIP is missing a replacement path")
        for name in names:
            if "\\" in name or ":" in name or any(part in ("", ".", "..") for part in name.split("/")):
                raise SystemExit(f"Unexpected ZIP path: {name!r}")

        with ZipFile(output, "x", ZIP_DEFLATED, compresslevel=6) as archive:
            for info in entries:
                name = info.filename
                source = (payload / name).open("rb") if name in overlays else original.open(info)
                with source, archive.open(name, "w") as target:
                    shutil.copyfileobj(source, target, length=1024 * 1024)

    catalog = hashlib.sha256()
    with ZipFile(output) as archive:
        if archive.namelist() != names:
            raise SystemExit("The new ZIP file list differs from the base file list")
        for name in sorted(names, key=lambda item: item.encode("utf-16-be")):
            with archive.open(name) as stream:
                digest = digest_file(stream)
            catalog.update(f"{name}\0{digest}\n".encode("utf-8"))

    actual = catalog.hexdigest().upper()
    if actual != os.environ["CATALOG_SHA"].upper():
        raise SystemExit(f"The new package does not match the expected Windows file catalog: {actual}")
    print(f"Validated {len(names)} files; Windows file catalog SHA-256 {actual}")


if __name__ == "__main__":
    main()
