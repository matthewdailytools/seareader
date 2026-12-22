#!/usr/bin/env python3
"""Run Android checks or publish unsigned candidates from a disposable project."""

import hashlib
import os
from pathlib import Path
import re
import shutil
import sqlite3
import struct
import subprocess
import sys
import time
from xml.etree import ElementTree
from zipfile import ZipFile


CANDIDATE_FILES = ("SeaReader-Android-unsigned.apk", "SeaReader-Android-unsigned.aab")


def prune_candidates(release, current=None, *, apply=True, minimum_age=24 * 60 * 60):
    """Keep the current candidate and newest rollback from the local package command."""
    candidates = []
    pinned_count = 0
    pinned_bytes = 0
    package_entries = {*CANDIDATE_FILES, "SHA256SUMS"}
    expected_size = sum(64 + 2 + len(name) + 1 for name in CANDIDATE_FILES)
    for directory in release.iterdir():
        if directory.is_symlink() or not directory.is_dir():
            continue
        if not re.fullmatch(r"[0-9a-f]{12}-[0-9a-f]{12}", directory.name):
            continue
        try:
            entries = {entry.name: entry for entry in directory.iterdir()}
            if set(entries) not in (package_entries, package_entries | {".keep"}):
                continue
            if any(entry.is_symlink() or not entry.is_file() for entry in entries.values()):
                continue
            manifest = entries["SHA256SUMS"]
            if manifest.stat().st_size not in (expected_size, expected_size + len(CANDIDATE_FILES)):
                continue
            lines = manifest.read_text(encoding="ascii").splitlines()
            hashes = [
                re.fullmatch(r"([0-9a-f]{64})  " + re.escape(name), line)
                for name, line in zip(CANDIDATE_FILES, lines)
            ]
            if len(lines) != len(CANDIDATE_FILES) or not all(hashes):
                continue
            if directory.name != "-".join(match[1][:12] for match in hashes):
                continue
            if ".keep" in entries:
                pinned_count += 1
                pinned_bytes += sum(entries[name].stat().st_size for name in CANDIDATE_FILES)
                continue
            # Adding or removing .keep changes the directory time, not the publication.
            candidates.append((manifest.stat().st_mtime, directory, tuple(match[1] for match in hashes)))
        except (FileNotFoundError, UnicodeError):
            continue

    others = sorted((item for item in candidates if item[1] != current), reverse=True)
    retained = 1 if current is not None else 2
    if current is None and pinned_count:
        print(f"Pinned Android candidates retained: {pinned_count} ({pinned_bytes / (1024 ** 2):,.1f} MiB of packages).")
    cutoff = time.time() - minimum_age
    expired = [directory for modified, directory, _ in others[retained:] if modified < cutoff]
    if expired:
        # Verify the rollback as well as the current publication before deleting older copies.
        for _, directory, hashes in others[:retained]:
            for name, digest in zip(CANDIDATE_FILES, hashes):
                if sha256(directory / name) != digest:
                    message = f"Cannot prune with a damaged retained package: {directory / name}"
                    if current is None and apply:
                        raise RuntimeError(message)
                    print(message, file=sys.stderr)
                    return 0

    reclaimed = 0
    for directory in expired:
        try:
            if apply:
                shutil.rmtree(directory)
            print(f"{'Removed' if apply else 'Would remove'} superseded Android candidate: {directory}")
            reclaimed += 1
        except FileNotFoundError:
            continue
    return reclaimed


def run(command):
    if os.name == "posix":
        os.execv(command[0], command)
    return subprocess.call(command)


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def access_candidates(release, action, *, preview=False):
    if release.is_symlink() or release.parent.is_symlink():
        raise RuntimeError(f"Expected a local Android release directory: {release}")
    lock_path = release / ".candidate-lock.sqlite3"
    if lock_path.is_symlink():
        raise RuntimeError(f"Expected a local Android publishing lock: {lock_path}")
    if preview and not lock_path.exists():
        return action()
    lock = sqlite3.connect(lock_path, timeout=120)
    try:
        lock.execute("BEGIN EXCLUSIVE")
        result = action()
        lock.commit()
        return result
    finally:
        lock.close()


def verify_release_share_manifest(manifest):
    android = "{http://schemas.android.com/apk/res/android}"
    application_id = "com.matthewdailytools.seareader"
    root = ElementTree.parse(manifest).getroot()
    if root.get("package") != application_id:
        raise RuntimeError(f"Unexpected Android release application ID: {root.get('package')}")
    activity = next((entry for entry in root.findall("./application/activity")
                     if entry.get(android + "name") == application_id + ".MainActivity"), None)
    if activity is None or activity.get(android + "exported") != "true":
        raise RuntimeError("Android release MainActivity must be exported for system sharing")

    required_types = {"text/plain", "application/epub+zip", "application/pdf"}
    for intent_filter in activity.findall("intent-filter"):
        actions = {node.get(android + "name") for node in intent_filter.findall("action")}
        categories = {node.get(android + "name") for node in intent_filter.findall("category")}
        mime_types = {node.get(android + "mimeType") for node in intent_filter.findall("data")}
        if ("android.intent.action.SEND_MULTIPLE" in actions
                and "android.intent.category.DEFAULT" in categories
                and required_types <= mime_types):
            return
    raise RuntimeError("Android release MainActivity must accept system sharing of multiple TXT, EPUB and PDF files")


def verify_native_page_alignment(bundle):
    page_size = 16 * 1024
    checked = 0
    for name in bundle.namelist():
        if not re.fullmatch(r"(?:[^/]+/)?lib/(?:arm64-v8a|x86_64)/[^/]+\.so", name):
            continue
        with bundle.open(name) as binary:
            header = binary.read(64)
            # Android's 64-bit ABIs use little-endian ELF.
            if len(header) != 64 or header[:6] != b"\x7fELF\x02\x01":
                raise RuntimeError(f"Expected a 64-bit Android ELF library in {name}")
            table = struct.unpack_from("<Q", header, 32)[0]
            entry_size, count = struct.unpack_from("<HH", header, 54)
            if entry_size != 56 or table + count * entry_size > bundle.getinfo(name).file_size:
                raise RuntimeError(f"Invalid ELF program header table in {name}")
            binary.seek(table)
            load_segments = 0
            for _ in range(count):
                kind, _, offset, address, _, _, _, alignment = struct.unpack("<II6Q", binary.read(entry_size))
                if kind == 1:  # PT_LOAD
                    load_segments += 1
                    if alignment < page_size or (address - offset) % page_size:
                        raise RuntimeError(f"Native library segment is not 16 KB aligned: {name}")
            if not load_segments:
                raise RuntimeError(f"No loadable ELF segments in {name}")
        checked += 1
    print(f"Verified 16 KB ELF alignment for {checked} native libraries in {Path(bundle.filename).name}.")


def publish_release(project, android):
    build = android / "app" / "build"
    verify_release_share_manifest(
        build / "intermediates/merged_manifests/release/processReleaseManifest/AndroidManifest.xml")
    print("Verified the Android release system share entry point.")
    outputs = build / "outputs"
    artifacts = dict(zip(CANDIDATE_FILES, (outputs / "apk/release/app-release-unsigned.apk",
                                         outputs / "bundle/release/app-release.aab")))
    hashes = {}
    for name, archive in artifacts.items():
        with ZipFile(archive) as bundle:
            if bundle.testzip() is not None:
                raise RuntimeError(f"Invalid Android archive: {archive}")
            verify_native_page_alignment(bundle)
        hashes[name] = sha256(archive)

    scratch = Path(os.environ["SEAREADER_SCRATCH"])
    release = project.parents[1] / "release" / "android"
    # Serialize promotion and pruning across concurrent package commands.
    access_candidates(release, lambda: promote_candidate(release, scratch, artifacts, hashes))


def promote_candidate(release, scratch, artifacts, hashes):
    destination = release / "-".join(digest[:12] for digest in hashes.values())
    checksums = "".join(f"{digest}  {name}\n" for name, digest in hashes.items())
    if not destination.exists():
        staged = scratch / "candidate"
        staged.mkdir()
        for name, source in artifacts.items():
            source.rename(staged / name)
        (staged / "SHA256SUMS").write_bytes(checksums.encode("ascii"))
        staged.rename(destination)
    manifest = destination / "SHA256SUMS"
    if destination.is_symlink() or manifest.is_symlink() or manifest.read_text(encoding="ascii") != checksums:
        raise RuntimeError(f"Published Android checksum manifest differs: {destination}")
    for name, digest in hashes.items():
        if sha256(destination / name) != digest:
            raise RuntimeError(f"Published Android archive differs: {destination / name}")
        print(f"{digest}  {destination / name}")
    os.utime(manifest, None)
    prune_candidates(release, destination)


def main(tasks):
    project = Path(__file__).resolve().parent
    if tasks and tasks[0] == "--prune-candidates":
        if tasks[1:] not in ([], ["--apply"]):
            raise SystemExit("--prune-candidates takes only the optional --apply flag")
        release = project.parents[1] / "release/android"
        apply = tasks[1:] == ["--apply"]
        reclaimed = 0
        if release.is_dir():
            reclaimed = access_candidates(release, lambda: prune_candidates(release, apply=apply, minimum_age=0),
                                          preview=not apply)
        if not reclaimed:
            print("No eligible superseded Android candidates.")
        return 0
    if not tasks or tasks[0] != "--in-scratch":
        wrapper = project.parents[1] / "scripts" / "with-scratch.py"
        publish_options = []
        if tasks == ["--package-release"]:
            release = project.parents[1] / "release" / "android"
            if release.is_symlink() or release.parent.is_symlink():
                raise RuntimeError(f"Expected a local Android release directory: {release}")
            publish_options = ["--publish-in", str(release)]
        return run([sys.executable, "-B", str(wrapper), *publish_options, sys.executable, "-B",
                    str(Path(__file__).resolve()), "--in-scratch", *tasks])

    tasks = tasks[1:] or [":app:assembleDebug"]
    package_release = tasks == ["--package-release"]
    if "--package-release" in tasks and not package_release:
        raise SystemExit("--package-release takes no Gradle task arguments")
    native = Path(os.environ["SEAREADER_SCRATCH"]) / "native"
    android = native / "android"
    (android / "app").mkdir(parents=True)
    for name in ("gradlew", "gradlew.bat", "gradle.properties", "settings.gradle.kts",
                 "app/build.gradle.kts"):
        shutil.copy2(project / name, android / name)
    local_properties = project / "local.properties"
    if local_properties.is_file():
        shutil.copy2(local_properties, android / local_properties.name)
    for name in ("gradle", "app/src"):
        shutil.copytree(project / name, android / name)
    shutil.copytree(project.parent / "SeaReader.Native" / "Assets",
                    native / "SeaReader.Native" / "Assets")
    if incoming := os.environ.get("SEAREADER_WINDOWS_ROUNDTRIP_INPUT"):
        shutil.copytree(incoming, android / "app/src/androidTest/assets/windows-r1")
    if not package_release:
        generator = project.parent / "tests/FormatFeed/mobile_fixtures.py"
        subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(native)],
                       check=True)
    gradle = android / ("gradlew.bat" if os.name == "nt" else "gradlew")
    gradle_command = [str(gradle), "--no-daemon", "-Pkotlin.compiler.execution.strategy=in-process"]
    os.chdir(android)
    if package_release:
        subprocess.run([*gradle_command, ":app:verifyReleaseApkAlignment",
                        ":app:bundleRelease", ":app:lintRelease"], check=True)
        publish_release(project, android)
        return 0
    return run([*gradle_command, *tasks])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
