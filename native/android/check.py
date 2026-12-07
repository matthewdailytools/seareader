#!/usr/bin/env python3
"""Run local Android build or test tasks with disposable Gradle outputs."""

import os
from pathlib import Path
import shutil
import subprocess
import sys


def run(command):
    if os.name == "posix":
        os.execv(command[0], command)
    return subprocess.call(command)


def main(tasks):
    project = Path(__file__).resolve().parent
    if not tasks or tasks[0] != "--in-scratch":
        wrapper = project.parents[1] / "scripts" / "with-scratch.py"
        return run([sys.executable, "-B", str(wrapper), sys.executable, "-B",
                    str(Path(__file__).resolve()), "--in-scratch", *tasks])

    tasks = tasks[1:] or [":app:assembleDebug"]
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
    gradle = android / ("gradlew.bat" if os.name == "nt" else "gradlew")
    os.chdir(android)
    return run([str(gradle), "--no-daemon", *tasks])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
