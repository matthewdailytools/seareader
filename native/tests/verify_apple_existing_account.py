#!/usr/bin/env python3
"""Upgrade an explicitly chosen iOS QA simulator and read back a synthetic book on its retained online account."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import uuid

import verify_apple_multilingual as qa


def simulator_record(device):
    devices = json.loads(qa.sim("list", "devices", "-j"))["devices"]
    return next((row for rows in devices.values() for row in rows if row["udid"] == device), None)


def library_root(device):
    return Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"


def book_index(shelf):
    return json.loads((shelf / "library.json").read_text())["books"]


def readback(shelf, digest, size, previous_offset, previous_bookmarks, *, published=False):
    book, = [row for row in book_index(shelf) if row["id"] == digest]
    filename = book["filename"]
    if filename != Path(filename).name:
        raise RuntimeError("Synthetic original has an invalid library filename")
    original = shelf / filename
    if original.is_symlink() or original.stat().st_size != size or hashlib.sha256(original.read_bytes()).hexdigest() != digest:
        raise RuntimeError("Actual downloaded synthetic original differs from the expected bytes")
    book_id = "txt:" + digest
    if published:
        # A locally imported original stays local provenance even after upload.
        # The UI has already verified the real account; require exactly one
        # matching account journal for this fresh, unique synthetic book.
        ledgers = []
        for path in (shelf / "CloudReading").glob("*-v1.json"):
            try:
                uuid.UUID(path.name.removesuffix("-v1.json"))
            except ValueError:
                continue
            candidate = json.loads(path.read_text())
            if book_id in candidate.get("remote", {}).get("books", {}):
                ledgers.append(candidate)
        if len(ledgers) != 1:
            raise RuntimeError("The uploaded synthetic book must belong to exactly one acknowledged account journal")
        ledger = ledgers[0]
    else:
        ownership = json.loads((shelf / "CloudReading/ownership-v1.json").read_text())
        account = str(uuid.UUID(ownership["originals"][digest]))
        ledger = json.loads((shelf / "CloudReading" / f"{account}-v1.json").read_text())
    remote = ledger["remote"]
    item = remote["books"][book_id]
    progress = remote["progress"][book_id]
    marks = [row for row in remote.get("bookmarks", {}).values() if row["bookId"] == book_id]
    local_offset = book["sourcePosition"]["offset"]
    remote_offset = progress["anchor"]["offset"]
    local_marks = {row["offset"] for row in book.get("marks", []) if row.get("noteOnly") is not True}
    remote_marks = {row["anchor"]["offset"] for row in marks if row["anchor"]["type"] == "txt"}
    pending = [op for op in ledger.get("pending", []) if op["id"] == book_id or
               (op.get("value") or {}).get("bookId") == book_id]
    if (not item["hasOriginal"] or item["sha256"] != digest or progress["anchor"]["type"] != "txt" or
            remote_offset != local_offset or remote_offset <= previous_offset or pending or
            len(remote_marks) <= previous_bookmarks or local_offset not in local_marks or local_offset not in remote_marks):
        raise RuntimeError("Synthetic book did not demonstrate a new acknowledged reading position and bookmark")
    return {"original_sha256": digest, "original_bytes": size, "local_offset": local_offset,
            "remote_offset": remote_offset, "remote_revision": progress["rev"],
            "remote_bookmarks": len(remote_marks), "pending_book_operations": len(pending)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="Existing authorized QA simulator UDID")
    parser.add_argument("--account", required=True, help="Expected retained account email, checked in the app")
    parser.add_argument("--title", required=True, help="Title of the explicit synthetic cloud-only TXT")
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--size", type=int, required=True)
    parser.add_argument("--previous-offset", type=int, required=True)
    parser.add_argument("--previous-bookmarks", type=int, required=True)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    parser.add_argument("--interactive-auth", action="store_true",
                        help="Open the real login page and wait for operator authorization if the retained account is unavailable")
    parser.add_argument("--publish-source", type=Path,
                        help="Import this new synthetic TXT through the installed app and verify it is uploaded")
    args = parser.parse_args()
    if (not re.fullmatch(r"[0-9a-f]{64}", args.sha256) or args.size <= 0 or
            args.previous_offset < 0 or args.previous_bookmarks < 0 or args.evidence_dir.exists()):
        parser.error("Use a valid synthetic sample baseline and a new evidence directory")
    if args.publish_source is not None:
        source = args.publish_source.resolve()
        if (not source.is_file() or source.suffix.lower() != ".txt" or source.stem != args.title or
                source.stat().st_size != args.size or hashlib.sha256(source.read_bytes()).hexdigest() != args.sha256 or
                args.previous_offset != 0 or args.previous_bookmarks != 0):
            parser.error("Publish only a newly generated synthetic TXT matching its declared title and bytes")
    record = simulator_record(args.device)
    if record is None:
        parser.error("The explicitly selected simulator does not exist")
    work = Path(os.environ["SEAREADER_SCRATCH"]) / "apple-existing-account"
    work.mkdir()
    ios, _ = qa.prepare_project(work)
    app, plan = qa.build_for_testing(ios, work, "existing-account", simulator_signing=True)
    started_here = record["state"] != "Booted"
    try:
        if started_here:
            qa.sim("boot", args.device)
        qa.sim("bootstatus", args.device, "-b")
        if args.interactive_auth:
            subprocess.run(["open", "-a", "Simulator"], check=True)
        shelf = library_root(args.device)
        existing = next((row for row in book_index(shelf) if row["id"] == args.sha256), None)
        if existing is not None:
            if args.publish_source is None:
                raise RuntimeError("The selected download sample is already on this simulator; choose a new test original")
            filename = existing["filename"]
            original = shelf / filename
            if (filename != Path(filename).name or original.is_symlink() or
                    hashlib.sha256(original.read_bytes()).hexdigest() != args.sha256 or
                    (existing.get("sourcePosition") or {}).get("offset", 0) != 0 or existing.get("marks")):
                raise RuntimeError("The existing synthetic import is not an untouched, verified original")
            print("Resuming an already imported synthetic original with unchanged bytes and no reading edits", flush=True)
        qa.sim("install", args.device, str(app))
        executable = qa.installed_executable_hash(args.device, app)
        print(f"Installed Release executable SHA-256 {executable}", flush=True)
        if args.publish_source is not None and existing is None:
            qa.sim("launch", args.device, qa.BUNDLE_ID, "-AppleLanguages", "(en)", "-resumeOnLaunch", "NO",
                   "-cloudAutomaticReadingSync", "NO")
            qa.open_sample(args.device, shelf, source)
            qa.sim("terminate", args.device, qa.BUNDLE_ID)
        plan = qa.test_plan_with_environment(plan, "existing-account", {
            "SEAREADER_EXISTING_ACCOUNT_EMAIL": args.account,
            "SEAREADER_EXISTING_ACCOUNT_BOOK_SHA256": args.sha256,
            "SEAREADER_EXISTING_ACCOUNT_BOOK_TITLE": args.title,
            "SEAREADER_EXISTING_ACCOUNT_INTERACTIVE_AUTH": "1" if args.interactive_auth else "0",
            "SEAREADER_EXISTING_ACCOUNT_PUBLISH": "1" if args.publish_source is not None else "0",
        })
        result = work / "online.xcresult"
        log = work / "online.log"
        with log.open("w") as output:
            run = subprocess.run(["xcodebuild", "test-without-building", "-xctestrun", str(plan),
                "-destination", f"platform=iOS Simulator,id={args.device}", "-parallel-testing-enabled", "NO",
                "-collect-test-diagnostics", "never", "-resultBundlePath", str(result),
                "-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/testExistingHostedAccountReadback"],
                stdout=output, stderr=subprocess.STDOUT)
        output = log.read_text()
        if "APPLE_EXISTING_ACCOUNT_AUTH_REQUIRED" in output:
            raise SystemExit("APPLE_EXISTING_ACCOUNT_AUTH_REQUIRED: existing QA sign-in needs operator authorization")
        if run.returncode or f"APPLE_EXISTING_ACCOUNT_SYNTHETIC_BOOK_SYNC_PASS {args.sha256}" not in output:
            raise RuntimeError("Existing-account native UI verification did not complete; the synthetic book may need a fresh baseline")
        verified = readback(library_root(args.device), args.sha256, args.size, args.previous_offset, args.previous_bookmarks,
                            published=args.publish_source is not None)
        verified["installed_executable_sha256"] = qa.installed_executable_hash(args.device, app)
        if verified["installed_executable_sha256"] != executable:
            raise RuntimeError("The installed executable changed during the verification")
        verified["simulator"] = record["name"]
        evidence = work / "evidence"
        evidence.mkdir()
        attachments = work / "attachments"
        subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(result),
                        "--output-path", str(attachments)], check=True, capture_output=True)
        manifest = json.loads((attachments / "manifest.json").read_text())
        files = [attachments / row["exportedFileName"] for test in manifest for row in test["attachments"]
                 if row["suggestedHumanReadableName"].startswith("ExistingAccount-SyntheticBook-Reader")]
        if len(files) != 1 or files[0].suffix.lower() != ".png":
            raise RuntimeError("Missing synthetic reader screenshot")
        shutil.copyfile(files[0], evidence / "reader.png")
        (evidence / "result.json").write_text(json.dumps(verified, ensure_ascii=False, indent=2) + "\n")
        shutil.copytree(evidence, args.evidence_dir)
        print(json.dumps(verified, ensure_ascii=False), flush=True)
        print("APPLE_EXISTING_ACCOUNT_READBACK_PASS", flush=True)
    finally:
        if started_here:
            subprocess.run(["xcrun", "simctl", "shutdown", args.device], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        os.execv(str(qa.ROOT / "scripts/with-scratch.sh"), ["with-scratch.sh", sys.executable, "-B", __file__, *sys.argv[1:]])
    main()
