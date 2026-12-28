"""Verify system Files or Photos selection and OCR clipboard output on Apple simulators."""

import argparse
import filecmp
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

import verify_apple_multilingual as qa


def make_images(work, *, photos=False):
    generator = work / "make-images.swift"
    generator.write_text("""
import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
if CommandLine.arguments.contains("--photos") {
    let width = 5000, height = 3000
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    ("SILVER LIGHTHOUSE" as NSString).draw(at: NSPoint(x: 370, y: 1400), withAttributes: [
        .font: NSFont.systemFont(ofSize: 330, weight: .bold), .foregroundColor: NSColor.black
    ])
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
        .write(to: folder.appendingPathComponent("QA-OCR-Photo.jpg"))
    exit(0)
}
for (name, title) in [("QA-OCR-Text.png", "SILVER LIGHTHOUSE"), ("QA-OCR-Blank.png", "")] {
    let image = NSImage(size: NSSize(width: 800, height: 320))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 800, height: 320).fill()
    (title as NSString).draw(at: NSPoint(x: 70, y: 140), withAttributes: [
        .font: NSFont.systemFont(ofSize: 48, weight: .bold), .foregroundColor: NSColor.black
    ])
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}
try Data([0x89, 0x50, 0x4e, 0x47]).write(to: folder.appendingPathComponent("QA-OCR-Broken.png"))
""", encoding="utf-8")
    subprocess.run(["swift", str(generator), str(work), *(["--photos"] if photos else [])], check=True)
    return sorted(work.glob("QA-OCR-*.jpg" if photos else "QA-OCR-*.png"))


def export_evidence(result, log, evidence, work):
    evidence.mkdir(parents=True)
    shutil.copy2(log, evidence / "test.log")
    attachments = work / f"attachments-{result.stem}"
    completed = subprocess.run(["xcrun", "xcresulttool", "export", "attachments",
                                "--path", str(result), "--output-path", str(attachments)], check=False)
    if completed.returncode != 0:
        return
    manifest = json.loads((attachments / "manifest.json").read_text())
    for test in manifest:
        for item in test["attachments"]:
            name = item["suggestedHumanReadableName"]
            if name.startswith(("Files-selection-", "OCR-result-")):
                shutil.copy2(attachments / item["exportedFileName"], evidence / name)
            elif item["isAssociatedWithFailure"]:
                shutil.copy2(attachments / item["exportedFileName"], evidence / item["exportedFileName"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", *qa.DEVICES), default="both")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1")
    parser.add_argument("--photos-only", action="store_true", help="Exercise the native Photos picker with a large JPEG")
    parser.add_argument("--files-list-view", action="store_true", help="Select the system Files list layout instead of its icon grid")
    parser.add_argument("--failure-evidence-dir", type=Path, help="Retain test failure attachments and log")
    parser.add_argument("--evidence-dir", type=Path, help="Retain explicit OCR result screenshots and test log")
    args = parser.parse_args()
    devices = qa.DEVICES if args.device == "both" else (args.device,)
    with TemporaryDirectory(prefix="seareader-apple-ocr-files-") as directory:
        work = Path(directory)
        ios, _ = qa.prepare_project(work)
        if not args.photos_only:
            qa.build_exchange_fixture_provider(work)
        images = make_images(work, photos=args.photos_only)
        build_name = "ocr-system-photos" if args.photos_only else "ocr-system-files"
        _, plan = qa.build_for_testing(ios, work, build_name)
        settings = plistlib.loads(plan.read_bytes())
        environment = settings["SeaReaderMultilingualUITests"].setdefault("EnvironmentVariables", {})
        environment["SEAREADER_OCR_PHOTOS_QA" if args.photos_only else "SEAREADER_OCR_FILES_QA"] = "1"
        if args.files_list_view:
            environment["SEAREADER_OCR_FILES_LIST"] = "1"
        plan.write_bytes(plistlib.dumps(settings))
        failures = []
        for profile in devices:
            label, model = qa.DEVICES[profile]
            with qa.booted_simulator(f"SeaReader OCR Files QA {label}", model, args.runtime) as device:
                if args.photos_only:
                    qa.sim("addmedia", device, *map(str, images))
                else:
                    qa.sim("install", device, str(work / "ExchangeFixtures.app"))
                    qa.sim("launch", device, qa.FIXTURE_BUNDLE_ID)
                    data = Path(qa.sim("get_app_container", device, qa.FIXTURE_BUNDLE_ID, "data"))
                    # This isolated fixture provider is shared with reading-data tests.
                    # Retain only the image inputs needed by this picker acceptance run.
                    for fixture in (data / "Documents").glob("QA-*.json"):
                        fixture.unlink()
                    for fixture in images:
                        shutil.copy2(fixture, data / "Documents" / fixture.name)
                subprocess.run(["xcrun", "simctl", "pbcopy", device], input=b"clipboard fixture", check=True)
                log = work / f"{device}.log"
                test = "testSystemPhotosAndClipboard" if args.photos_only else "testSystemFilesAndClipboard"
                result = work / f"{device}.xcresult"
                try:
                    qa.recorded_run([
                        "xcodebuild", "test-without-building", "-xctestrun", str(plan),
                        "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                        "-resultBundlePath", str(result),
                        f"-only-testing:SeaReaderMultilingualUITests/OCRFilesAcceptance/{test}",
                    ], log, label=label)
                except RuntimeError as error:
                    if args.failure_evidence_dir is not None:
                        evidence = args.failure_evidence_dir / f"{profile}-{device}"
                        export_evidence(result, log, evidence, work)
                    failures.append(f"{label}: {error}")
                    print(f"{label} Files/Photos UI test failed; continuing independent devices", flush=True)
                    continue
                output = log.read_text()
                markers = ("FILES_CANCELLED", "PHOTO_COPIED") if args.photos_only else (
                    "TEXT_COPIED", "BLANK_REJECTED", "BROKEN_REJECTED",
                )
                for marker in markers:
                    if f"APPLE_MULTILINGUAL_OCR_{marker}" not in output:
                        raise RuntimeError(f"{label} did not verify {marker}")
                if qa.sim("pbpaste", device) != "SILVER LIGHTHOUSE":
                    raise RuntimeError(f"{label} clipboard did not match the recognized text")
                print(f"{label} clipboard matches SILVER LIGHTHOUSE", flush=True)
                if args.evidence_dir is not None:
                    export_evidence(result, log, args.evidence_dir / f"{profile}-{device}", work)
                if args.photos_only:
                    data = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data"))
                    photo, = images
                    if any(path.is_file() and filecmp.cmp(path, photo, shallow=False) for path in data.rglob("*")):
                        raise RuntimeError(f"{label} retained a byte-identical copy of the source photo")
                    print(f"{label} data container has no byte-identical copy of the source photo", flush=True)
        if failures:
            raise RuntimeError("\n".join(failures))


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = qa.ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
