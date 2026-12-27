#!/usr/bin/env python3
"""Capture actual native iPhone and iPad pages from disposable synthetic libraries."""
import argparse
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys

import verify_apple_multilingual as qa


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", "iphone-se", "ipad"), default="both")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1")
    parser.add_argument("--evidence-dir", type=Path, required=True)
    parser.add_argument("--reading", action="store_true", help="Also run the existing six-language Release reading regression on the same build")
    args = parser.parse_args()
    if args.evidence_dir.exists():
        parser.error("The evidence directory must be new")
    work = Path(os.environ["SEAREADER_SCRATCH"]) / "apple-parity-pages"
    work.mkdir()
    ios, samples = qa.prepare_project(work)
    subprocess.run([sys.executable, "-B", str(qa.ROOT / "native/tests/FormatFeed/mobile_fixtures.py"),
                    "--native-root", str(work / "native")], check=True)
    pdf = samples / "parity-harbor.pdf"
    shutil.copyfile(ios / "Tests/Fixtures/mobile-duplicate-page-labels.pdf", pdf)
    app, plan = qa.build_for_testing(ios, work, "parity", simulator_signing=True)
    plan = qa.test_plan_with_environment(plan, "parity-pages", {"SEAREADER_PARITY_PAGES": "1"})
    evidence = args.evidence_dir
    evidence.mkdir(parents=True)
    pages = ("home", "library", "import", "sources", "downloads-empty", "settings", "reader", "reader-tools",
             "contents", "search", "bookmarks-notes", "translation", "translation-unavailable", "ocr", "reader-sync-queue", "reader-cloud-account")
    devices = ("iphone-se", "ipad") if args.device == "both" else (args.device,)
    for key in devices:
        label, device_type = qa.DEVICES[key]
        with qa.booted_simulator(f"SeaReader Parity Pages {label}", device_type, args.runtime) as device:
            qa.prepare_shelf_fixtures(device, label, app, [samples / "en.txt", samples / "ja-vertical.epub", pdf], home_resume=True)
            print(f"{label} installed Release executable SHA-256 {qa.installed_executable_hash(device, app)}", flush=True)
            result = work / f"{key}.xcresult"
            qa.recorded_run(["xcodebuild", "test-without-building", "-xctestrun", str(plan), "-destination",
                             f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                             "-collect-test-diagnostics", "never", "-resultBundlePath", str(result),
                             "-only-testing:SeaReaderMultilingualUITests/ParityPageTests/testNativePageEvidence"],
                            work / f"{key}.log", label=label)
            attachments = work / f"{key}-attachments"
            subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(result),
                            "--output-path", str(attachments)], check=True, capture_output=True)
            manifest = json.loads((attachments / "manifest.json").read_text())
            for name in pages:
                files = [attachments / item["exportedFileName"] for test in manifest for item in test["attachments"]
                         if re.match(rf"^Parity-{re.escape(name)}(?:[_.]|$)", item["suggestedHumanReadableName"])]
                if len(files) != 1 or files[0].suffix.lower() != ".png":
                    raise RuntimeError(f"Missing unique {key} screenshot: {name}")
                shutil.copyfile(files[0], evidence / f"{key}-{name}.png")
    if args.reading:
        multilingual = sorted(path for path in samples.iterdir() if path.suffix in (".txt", ".epub"))
        if len(multilingual) != 12:
            raise RuntimeError("Expected twelve multilingual original files")
        qa.verify_runtime(args.runtime, devices, app, plan, multilingual, work, "reading",
                          reader_evidence=evidence / "multilingual")


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        os.execv(str(qa.ROOT / "scripts/with-scratch.sh"), ["with-scratch.sh", sys.executable, "-B", __file__, *sys.argv[1:]])
    main()
