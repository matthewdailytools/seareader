#!/usr/bin/env python3
"""Run Android checks or publish unsigned candidates from a disposable project."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile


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


def publish_release(project, android):
    outputs = android / "app" / "build" / "outputs"
    artifacts = {
        "SeaReader-Android-unsigned.apk": outputs / "apk/release/app-release-unsigned.apk",
        "SeaReader-Android-unsigned.aab": outputs / "bundle/release/app-release.aab",
    }
    hashes = {}
    for name, archive in artifacts.items():
        with ZipFile(archive) as bundle:
            if bundle.testzip() is not None:
                raise RuntimeError(f"Invalid Android archive: {archive}")
        hashes[name] = sha256(archive)

    release = project.parents[1] / "release" / "android"
    release.mkdir(parents=True, exist_ok=True)
    destination = release / "-".join(digest[:12] for digest in hashes.values())
    checksums = "".join(f"{digest}  {name}\n" for name, digest in hashes.items())
    if not destination.exists():
        with tempfile.TemporaryDirectory(prefix=".seareader-", dir=release) as pending:
            staged = Path(pending) / destination.name
            staged.mkdir()
            for name, source in artifacts.items():
                shutil.copy2(source, staged / name)
            (staged / "SHA256SUMS").write_text(checksums, encoding="ascii")
            try:
                staged.rename(destination)
            except OSError:
                if not destination.is_dir():
                    raise
    if (destination / "SHA256SUMS").read_text(encoding="ascii") != checksums:
        raise RuntimeError(f"Published Android checksum manifest differs: {destination}")
    for name, digest in hashes.items():
        if sha256(destination / name) != digest:
            raise RuntimeError(f"Published Android archive differs: {destination / name}")
        print(f"{digest}  {destination / name}")


def main(tasks):
    project = Path(__file__).resolve().parent
    if not tasks or tasks[0] != "--in-scratch":
        wrapper = project.parents[1] / "scripts" / "with-scratch.py"
        return run([sys.executable, "-B", str(wrapper), sys.executable, "-B",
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
    if not package_release:
        generator = project.parent / "tests/FormatFeed/mobile_fixtures.py"
        subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(native)],
                       check=True)
    gradle = android / ("gradlew.bat" if os.name == "nt" else "gradlew")
    os.chdir(android)
    if package_release:
        subprocess.run([str(gradle), "--no-daemon", ":app:assembleRelease",
                        ":app:bundleRelease", ":app:lintRelease"], check=True)
        publish_release(project, android)
        return 0
    return run([str(gradle), "--no-daemon", *tasks])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
