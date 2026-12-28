#!/usr/bin/env python3
"""Verify native iPhone-to-iPad sync with an operator completing WorkOS in Safari."""

import argparse
from functools import partial
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys

import verify_apple_multilingual as qa


def build_candidate(ios, work):
    subprocess.run(["xcodegen", "generate"], cwd=ios, check=True)
    build = work / "build"
    qa.recorded_run([
        "xcodebuild", "-scheme", qa.SCHEME, "-configuration", "Debug",
        "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", str(build),
        f"ARCHS={platform.machine()}", "CODE_SIGNING_ALLOWED=YES", "CODE_SIGN_IDENTITY=-", "CODE_SIGNING_REQUIRED=YES",
        "ENABLE_DEBUG_DYLIB=NO",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG SEAREADER_LIVE_WORKOS_QA", "build-for-testing",
    ], work / "build.log", cwd=ios)
    products = build / "Build/Products"
    plan, = products.glob("*.xctestrun")
    app = products / "Debug-iphonesimulator/SeaReader.app"
    subprocess.run(["codesign", "--verify", "--strict", str(app)], check=True)
    return app, plan


def verify_stage(device, stage, app, plan, sample, work, certificate, *, preflight=False):
    if certificate is not None:
        qa.sim("keychain", device, "add-root-cert", str(certificate))
    if stage == "publish":
        qa.prepare_shelf_fixtures(device, stage, app, [sample])
    else:
        qa.sim("install", device, str(app))
    digest = qa.installed_executable_hash(device, app)
    print(f"{stage} simulator {device} installed executable SHA-256 {digest}", flush=True)
    def data_container():
        return Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data"))

    receipt = work / f"{stage}-operator-complete"
    print(f"{stage} optional operator receipt: {receipt}", flush=True)
    plan = qa.test_plan_with_environment(plan, stage, {"SEAREADER_WORKOS_LIVE_STAGE": stage,
                                                       "SEAREADER_WORKOS_DEFAULT_STAGING": "1" if certificate is None else "0",
                                                       "SEAREADER_WORKOS_PREFLIGHT": "1" if preflight else "0",
                                                       "SEAREADER_WORKOS_OPERATOR_RECEIPT": str(receipt),
                                                       "SEAREADER_WORKOS_FIXTURE_SHA256": hashlib.sha256(sample.read_bytes()).hexdigest()})
    log = work / f"{stage}.log"
    command = [
        "xcodebuild", "test-without-building", "-xctestrun", str(plan),
        "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
        "-collect-test-diagnostics", "never", "-resultBundlePath", str(work / f"{stage}.xcresult"),
        "-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/testHostedWorkOSHandoffAndReadingSync",
    ]
    markers = []
    with log.open("w", buffering=1, encoding="utf-8") as output:
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        with process.stdout as lines:
            for line in lines:
                output.write(line)
                if line.startswith("APPLE_LIVE_WORKOS_"):
                    marker = line.rstrip()
                    markers.append(marker)
                    print(marker, flush=True)
                    if marker == f"APPLE_LIVE_WORKOS_SAFARI_READY {stage}":
                        browser_url = data_container() / "Library/Application Support/SeaReader-WorkOS-QA/browser-url"
                        print(f"{stage} optional browser handoff file: {browser_url}", flush=True)
                elif line.startswith("APPLE_WORKOS_PASSWORD_FIELD "):
                    print(line.rstrip(), flush=True)
    status = process.wait()
    shelf = data_container() / "Library/Application Support/SeaReader"
    if status != 0:
        failures = [line.strip() for line in log.read_text().splitlines() if ": error: " in line]
        identifier = hashlib.sha256(sample.read_bytes()).hexdigest()
        index = shelf / "library.json"
        if index.is_file():
            fixture = next((book for book in json.loads(index.read_text())["books"] if book["id"] == identifier), None)
            if fixture is not None:
                print("Local fixture title and source position:", fixture["title"], fixture.get("sourcePosition"), flush=True)
        for path in (shelf / "CloudReading").glob("*-v1.json"):
            remote = json.loads(path.read_text()).get("remote", {}).get("books", {})
            if remote:
                fixture = remote.get(f"txt:{identifier}")
                print("Synced book count:", len(remote), "target original available:",
                      fixture.get("hasOriginal") if fixture else "fixture missing", flush=True)
        raise RuntimeError(f"{stage} native test failed\n" + "\n".join(failures[-6:]))
    if preflight:
        if markers != [f"APPLE_LIVE_WORKOS_SAFARI_READY {stage}", f"APPLE_LIVE_WORKOS_PREFLIGHT_PASS {stage}"]:
            raise RuntimeError(f"{stage} did not reach and cancel the hosted sign-in form")
        return None
    if (len(markers) != 4 or markers[0] != f"APPLE_LIVE_WORKOS_SAFARI_READY {stage}" or
            markers[1] not in {f"APPLE_LIVE_WORKOS_HOSTED_CALLBACK {stage} {route}" for route in ("safari", "external")} or
            markers[2:] != [f"APPLE_LIVE_WORKOS_READING_SYNC {stage}", f"APPLE_LIVE_WORKOS_KEYCHAIN_SIGN_OUT {stage}"]):
        raise RuntimeError(f"{stage} did not complete every native WorkOS checkpoint")

    book, = json.loads((shelf / "library.json").read_text())["books"]
    original = sample.read_bytes()
    identifier = hashlib.sha256(original).hexdigest()
    if book["id"] != identifier or (shelf / book["filename"]).read_bytes() != original:
        raise RuntimeError(f"{stage} library original did not match the fixture")
    if book["title"] != sample.stem:
        raise RuntimeError(f"{stage} library title did not match the original cloud title")
    anchor = book["sourcePosition"]
    mark, = book["marks"]
    if anchor["offset"] <= 0 or mark["offset"] <= 0 or mark.get("noteOnly"):
        raise RuntimeError(f"{stage} did not retain the nonzero source location and bookmark")
    bookmark = dict(chapter=mark["chapter"], offset=mark["offset"], label=mark.get("bookmarkLabel", mark["note"]))
    print(f"{stage} original SHA-256 {identifier} source {anchor} bookmark {bookmark}", flush=True)
    return anchor, bookmark


def reading_fixture(fixtures):
    sample = fixtures / "workos-native-harbor.txt"
    sample.write_text(
        "Chapter 1: The Departure\n\nThe lighthouse is still dark.\n\n" +
        "The morning crew waited for a clear route through the harbor.\n\n" * 35 +
        "Chapter 2: The Return\n\nThe harbor signal was restored.\n\n" +
        "The crew returned to the lighthouse on the sheltered side of the bay.\n\n" * 15,
        encoding="utf-8",
    )
    return sample


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--root-certificate", type=Path,
                        help="PEM or DER root for the local WorkOS preview at https://localhost:8787")
    target.add_argument("--default-staging", action="store_true",
                        help="Use the normal online staging endpoint with a dedicated WorkOS QA account")
    target.add_argument("--progress-review", action="store_true",
                        help="Exercise conflict review and system sharing into an open account on iPhone SE and iPad using loopback")
    target.add_argument("--bookmark-review", action="store_true",
                        help="Review same-name bookmarks and confirm local and cloud deletions on isolated iPhone SE and iPad")
    target.add_argument("--session-recovery", action="store_true",
                        help="Retry an unavailable account and sign out on isolated iPhone SE and iPad using loopback")
    parser.add_argument("--replace-from-ref", metavar="REVISION",
                        help="With --session-recovery, seed the isolated Keychain in an older app before upgrading")
    target.add_argument("--browse-original", action="store_true",
                        help="Browse and transfer a cloud original without the first sync on iPhone SE and iPad")
    target.add_argument("--fixed-resume", action="store_true",
                        help="Download a PDF and a fixed EPUB, check cold home cards and open the physical page")
    target.add_argument("--integrated-shelf", action="store_true",
                        help="Verify installed integrated shelf, sync queue, same-title versions and direct original download")
    target.add_argument("--original-download", action="store_true",
                        help="Cancel and confirm downloads of same-title editions on isolated iPhone SE and iPad using loopback")
    parser.add_argument("--integrated-device", choices=("both", "iphone-se", "ipad"), default="both",
                        help="Limit a retry of the integrated shelf to one simulator")
    parser.add_argument("--integrated-evidence-dir", type=Path,
                        help="Export synthetic integrated shelf screenshots to a new directory")
    parser.add_argument("--integrated-appearance", choices=("light", "dark", "both"), default=None,
                        help="Apply one or both system appearances to the integrated shelf simulators")
    large = parser.add_mutually_exclusive_group()
    large.add_argument("--integrated-large-text", action="store_true",
                       help="Additionally verify the integrated queue at maximum accessibility text size")
    large.add_argument("--integrated-large-text-only", action="store_true",
                       help="Recheck only the maximum accessibility text size on the selected simulators")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1")
    parser.add_argument("--preflight", action="store_true",
                        help="Open and cancel the hosted sign-in form without supplying an identity")
    parser.add_argument("--stage", choices=("both", "publish", "retrieve"), default="both",
                        help="Rerun only the selected stage against the same environment")
    args = parser.parse_args()
    if args.integrated_evidence_dir is not None and (not args.integrated_shelf or args.integrated_evidence_dir.exists()):
        parser.error("--integrated-evidence-dir requires --integrated-shelf and a new directory")
    if args.integrated_device != "both" and not args.integrated_shelf:
        parser.error("--integrated-device requires --integrated-shelf")
    if (args.integrated_appearance is not None or args.integrated_large_text or args.integrated_large_text_only) and not args.integrated_shelf:
        parser.error("Appearance and large-text options require --integrated-shelf")
    if args.replace_from_ref is not None and (not args.session_recovery or not args.replace_from_ref.strip()):
        parser.error("--replace-from-ref requires --session-recovery and a non-empty revision")
    local = args.progress_review or args.bookmark_review or args.session_recovery or args.original_download or args.browse_original or args.fixed_resume or args.integrated_shelf
    if local and (args.preflight or args.stage != "both"):
        parser.error("Local account tests are independent of WorkOS preflight and handoff stages")
    certificate = args.root_certificate.resolve(strict=True) if args.root_certificate else None
    work = Path(os.environ["SEAREADER_SCRATCH"]) / "native-workos"
    work.mkdir()
    print(f"Disposable Apple WorkOS run: {work}", flush=True)
    ios, fixtures = qa.prepare_project(work)
    if args.fixed_resume:
        generator = qa.ROOT / "native/tests/FormatFeed/mobile_fixtures.py"
        subprocess.run([sys.executable, "-B", str(generator), "--native-root", str(work / "native")], check=True)
    sample = reading_fixture(fixtures)
    previous = None
    if args.replace_from_ref:
        previous_ios = qa.prepare_previous_project(work, ios, args.replace_from_ref)
        previous = build_candidate(previous_ios, work / "previous")
    app, plan = build_candidate(ios, work)
    if local:
        from apple_cloud_review import verify_bookmark_review, verify_original_download, verify_review, verify_session_recovery
        if args.progress_review:
            qa.build_exchange_fixture_provider(work)
            verify = verify_review
        elif args.fixed_resume:
            from apple_cloud_review import verify_fixed_resume
            verify = verify_fixed_resume
        elif args.original_download or args.browse_original or args.integrated_shelf:
            verify = partial(verify_original_download, browse=args.browse_original, integrated=args.integrated_shelf)
        elif args.session_recovery:
            verify = partial(verify_session_recovery, previous=previous)
        else:
            verify = verify_bookmark_review
        devices = ("iphone-se", "ipad") if args.integrated_device == "both" else (args.integrated_device,)
        appearances = ("light", "dark") if args.integrated_appearance == "both" else (args.integrated_appearance,)
        runs = [(device_key, appearance, f"{device_key}-{appearance}" if len(appearances) > 1 else device_key, False)
                for device_key in devices for appearance in appearances]
        if args.integrated_large_text_only:
            runs = []
        if args.integrated_large_text or args.integrated_large_text_only:
            runs = [(device_key, "dark", f"{device_key}-large-dark", True) for device_key in devices] + runs
        for device_key, appearance, key, large_text in runs:
            label, device_type = qa.DEVICES[device_key]
            with qa.booted_simulator(f"SeaReader Cloud Review {label}", device_type, args.runtime) as device:
                if appearance is not None:
                    qa.sim("ui", device, "appearance", appearance)
                    if qa.sim("ui", device, "appearance") != appearance:
                        raise RuntimeError(f"{label} did not retain {appearance} appearance")
                    print(f"{label} system appearance {appearance}", flush=True)
                if large_text:
                    category = "accessibility-extra-extra-extra-large"
                    qa.sim("ui", device, "content_size", category)
                    if qa.sim("ui", device, "content_size") != category:
                        raise RuntimeError(f"{label} did not retain maximum accessibility text size")
                    verify(device, key, app, plan, sample, work, large_text=True)
                else:
                    verify(device, key, app, plan, sample, work)
            if args.integrated_evidence_dir is not None:
                import json
                import shutil
                attachments = work / f"{key}-attachments"
                subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(work / f"{key}.xcresult"),
                                "--output-path", str(attachments)], check=True, capture_output=True)
                manifest = json.loads((attachments / "manifest.json").read_text())
                names = ("large-home", "large-overview", "large-catalog-header", "large-catalog", "large-history-accepted", "large-history-candidate") if large_text else ("all", "sync-queue", "downloaded", "file-task", "history")
                screenshots = {}
                for name in names:
                    files = [attachments / item["exportedFileName"] for test in manifest for item in test["attachments"]
                             if re.match(rf"^CloudShelf-{re.escape(name)}(?:[_.]|$)", item["suggestedHumanReadableName"])]
                    if len(files) != 1 or files[0].suffix.lower() != ".png":
                        raise RuntimeError(f"Expected one screenshot for {key} {name}")
                    screenshots[name] = files[0]
                # Publish evidence from completed profiles before beginning the next simulator.
                args.integrated_evidence_dir.mkdir(parents=True, exist_ok=True)
                for name, file in screenshots.items():
                    shutil.copyfile(file, args.integrated_evidence_dir / f"{key}-{name}.png")
        if args.session_recovery:
            label, device_type = qa.DEVICES["iphone-se"]
            with qa.booted_simulator(f"SeaReader Cloud Review {label} restored", device_type, args.runtime) as device:
                verify(device, "iphone-se-restored", app, plan, sample, work)
        return
    results = []
    for stage, key in (("publish", "iphone"), ("retrieve", "ipad")):
        if args.stage not in ("both", stage):
            continue
        label, device_type = qa.DEVICES[key]
        with qa.booted_simulator(f"SeaReader Hosted WorkOS QA {label}", device_type, args.runtime) as device:
            results.append(verify_stage(device, stage, app, plan, sample, work, certificate, preflight=args.preflight))
    if args.stage == "both" and not args.preflight:
        if results[0] != results[1]:
            raise RuntimeError("iPad source location or bookmark differs from the one published on iPhone")
        print(f"APPLE_LIVE_WORKOS_CROSS_DEVICE_PASS {hashlib.sha256(sample.read_bytes()).hexdigest()}", flush=True)


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = qa.ROOT / "scripts/with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
