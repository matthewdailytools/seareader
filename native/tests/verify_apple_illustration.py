"""Exercise native EPUB illustration inspection in disposable Apple simulators."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

import verify_apple_multilingual as qa


def illustration_fixtures(work, native):
    generator = qa.ROOT / "native/tests/FormatFeed/mobile_fixtures.py"
    subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(native)], check=True)
    shared = native / "android/app/src/androidTest/assets"
    directory = work / "illustrations"
    directory.mkdir()
    entries = []
    for kind in ("horizontal", "vertical"):
        name = f"mobile-epub-illustration-{kind}"
        book = shared / (name + ".epub")
        shutil.copy2(book, directory)
        entries.append({"name": name, "title": f"Harbor Chart {kind.title()}"})
        print(f"{book.name} SHA-256 {hashlib.sha256(book.read_bytes()).hexdigest()}", flush=True)
    (directory / "manifest.json").write_text(json.dumps(entries), encoding="utf-8")
    return sorted(directory.glob("*.epub"))


def verify_device(device, label, app, test_plan, samples, work, baseline):
    qa.prepare_shelf_fixtures(device, label, app, samples)
    digest = qa.installed_executable_hash(device, app)
    print(f"{label} installed executable SHA-256 {digest}", flush=True)
    exchange = work / f"{device}-exchange"
    exchange.mkdir()
    environment = {"SEAREADER_TEST_SHELF_EXCHANGE": str(exchange), "SEAREADER_ILLUSTRATION_BASELINE": str(int(baseline))}
    test_plan = qa.test_plan_with_environment(test_plan, device, environment)
    log = work / f"{device}.log"
    qa.recorded_run([
        "xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
        "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
        "-collect-test-diagnostics", "never", "-resultBundlePath", str(work / f"{device}.xcresult"),
        "-only-testing:SeaReaderMultilingualUITests/IllustrationInspectionAcceptance",
    ], log, shelf_exchange=(device, exchange))
    marker = "APPLE_ILLUSTRATION_BASELINE " if baseline else "APPLE_ILLUSTRATION_PASS "
    milestones = [line for line in log.read_text().splitlines() if line.startswith(marker)]
    for milestone in milestones:
        print(f"{label} {milestone}", flush=True)
    if len(milestones) != 2:
        raise RuntimeError(f"{label} did not complete both horizontal and vertical EPUBs")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", "iphone", "ipad"), default="both")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1")
    parser.add_argument("--baseline-ref", help="Verify missing detail on an unmodified Git revision")
    args = parser.parse_args()
    selection = ("iphone", "ipad") if args.device == "both" else (args.device,)
    with TemporaryDirectory(prefix="seareader-apple-illustration-") as directory:
        work = Path(directory).resolve()
        ios, _ = qa.prepare_project(work)
        tests = ios / "UITests"
        for source in tests.glob("*.swift"):
            if source.name != "IllustrationInspectionAcceptance.swift":
                source.unlink()
        if args.baseline_ref:
            shutil.rmtree(ios / "Sources")
            archived = subprocess.check_output(["git", "archive", args.baseline_ref, "native/ios/Sources"], cwd=qa.ROOT)
            subprocess.run(["tar", "-xf", "-", "-C", str(work)], check=True, input=archived)
        samples = illustration_fixtures(work, ios.parent)
        app, plan = qa.build_for_testing(ios, work, "illustration")
        for kind in selection:
            label, device_type = qa.DEVICES[kind]
            with qa.booted_simulator(f"SeaReader Illustration QA {label}", device_type, args.runtime) as device:
                verify_device(device, label, app, plan, samples, work, bool(args.baseline_ref))


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = qa.ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
