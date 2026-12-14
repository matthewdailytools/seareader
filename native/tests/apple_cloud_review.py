"""Loopback fixture for native reading-position controls and a live system share."""

from http.server import BaseHTTPRequestHandler, HTTPServer
import hashlib
import json
from pathlib import Path
from threading import Thread
from urllib.parse import parse_qs, urlsplit
import uuid

import verify_apple_multilingual as qa


def verify_review(device, key, app, plan, sample, work):
    sender = work / "ExchangeFixtures.app"
    qa.sim("install", device, str(sender))
    # Open the sender before the reading review so first launch cannot interrupt
    # the trip from the signed-in form to the system sheet and back.
    qa.sim("launch", device, qa.FIXTURE_BUNDLE_ID, "-bookFixture", "YES")
    shared_bytes = (sender / "QA-Original.epub").read_bytes()
    shared_digest = hashlib.sha256(shared_bytes).hexdigest()
    shared_id = f"epub:{shared_digest}"
    qa.prepare_shelf_fixtures(device, key, app, [sample])
    print(f"{key} installed executable SHA-256 {qa.installed_executable_hash(device, app)}", flush=True)
    def current_shelf():
        # XCTest can move the app's data container when it reinstalls the signed test host.
        root = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data"))
        return root / "Library/Application Support/SeaReader"

    index = current_shelf() / "library.json"
    library = json.loads(index.read_text())
    library["books"][0].update(opened=100, location=1, readingPageCount=19, sourcePosition={"chapter": 0, "offset": 21})
    index.write_text(json.dumps(library))
    digest = hashlib.sha256(sample.read_bytes()).hexdigest()
    book_id = f"txt:{digest}"
    identity = dict(accountId=str(uuid.uuid4()), deviceId="simulator", email="reader@example.test")
    book = dict(id=book_id, bookId=book_id, rev=1, title=sample.stem, author="", format="txt",
                sha256=digest, hasOriginal=False)
    shared = dict(id=shared_id, bookId=shared_id, rev=1, title="Harbor Notes", author="", format="epub",
                  sha256=shared_digest, hasOriginal=False)
    anchor = lambda offset: dict(type="txt", offset=offset, encoding="utf-8")
    progress = dict(id=book_id, bookId=book_id, rev=1, anchor=anchor(75), percent=5)
    candidates = [dict(id=name, bookId=book_id, rev=1, anchor=anchor(offset), percent=offset / 10,
                       deviceName="Other Reader", createdAt=order)
                  for order, (name, offset) in enumerate([("older", 230), ("newer", 340), ("late", 450)])]
    events, attempts, requests = [], [], []
    keep = key == "ipad"
    target = None if keep else "older"

    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def log_request(self, code="-", size="-"):
            requests.append((self.command, urlsplit(self.path).path, code))

        def reply(self, data):
            payload = json.dumps(data).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path == "/api/v1/me":
                self.reply(identity)
            elif url.path == "/api/v1/sync/snapshot":
                self.reply(dict(books=[book, shared], progress=[progress], conflicts=candidates[:2], bookmarks=[], cursor=1))
            elif url.path == "/api/v1/sync/pull":
                cursor = int(parse_qs(url.query)["cursor"][0])
                self.reply(dict(changes=events[cursor - 1:], cursor=1 + len(events), hasMore=False))
            else:
                self.send_error(404)

        def do_POST(self):
            if self.path != "/api/v1/sync/push":
                return self.send_error(404)
            operations = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["operations"]
            attempts.extend(operations)
            if len(operations) != 1 or operations[0]["type"] != "progress.resolve":
                return self.send_error(400)
            op = operations[0]
            if len(attempts) == 1:
                # A competing reader submits after the client's preflight pull.
                events.append(dict(kind="conflict", id="late", entity=candidates[-1]))
                receipt = dict(status="conflict", code="candidates_changed")
            else:
                selected = op["value"]["candidateId"]
                row = progress if selected is None else next(c for c in candidates if c["id"] == selected)
                updated = dict(progress, anchor=row["anchor"], rev=2, percent=row["percent"])
                events.append(dict(kind="progress", id=book_id, entity=updated))
                events.extend(dict(kind="conflict", id=c["id"], entity=None) for c in candidates)
                receipt = dict(status="applied", entity=updated, rev=2)
            self.reply(dict(results=[dict(receipt, opId=op["opId"])]))

    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        test_plan = qa.test_plan_with_environment(plan, key, {
            "SEAREADER_REVIEW_FIXTURE_ACCOUNT": identity["accountId"],
            "SEAREADER_REVIEW_FIXTURE_PORT": str(server.server_port),
            "SEAREADER_REVIEW_FIXTURE_SHA256": digest,
            "SEAREADER_REVIEW_SHARE_SHA256": shared_digest,
            "SEAREADER_REVIEW_KEEP_CURRENT": "1" if keep else "0",
        })
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            qa.recorded_run([
                "xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
                "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                "-collect-test-diagnostics", "never", "-resultBundlePath", str(work / f"{key}.xcresult"),
                "-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/testReadingPositionReview",
            ], work / f"{key}.log", label=key)
        except RuntimeError:
            if len(attempts) < 2:
                # Sharing only starts after the review. An unresponsive simulator may also
                # be unable to answer get_app_container following a launch failure.
                raise
            # Distinguish a stale account form from an extension delivery failure.
            shelf = current_shelf()
            if (shelf / "library.json").is_file():
                books = json.loads((shelf / "library.json").read_text())["books"]
                delivered = any(row["id"] == shared_digest and (shelf / row["filename"]).is_file() and
                                (shelf / row["filename"]).read_bytes() == shared_bytes for row in books)
                print(f"{key} shared EPUB present with original bytes: {delivered}", flush=True)
            raise
        finally:
            server.shutdown()
            thread.join()

    expected = [dict(candidateId="older", candidateCount=2), dict(candidateId=target, candidateCount=3)]
    if ([op["value"] for op in attempts] != expected or len({op["opId"] for op in attempts}) != 2 or
            any(op["baseRev"] != 1 or op["id"] != book_id for op in attempts)):
        raise RuntimeError(f"{key} unexpected reading position operations: {attempts}")
    # The last resolution has exactly one follow-up pull. Local sharing must not
    # initiate another sync, download, or upload to make the new button appear.
    if (requests[-2:] != [("POST", "/api/v1/sync/push", 200), ("GET", "/api/v1/sync/pull", 200)] or
            any(code != 200 for _, _, code in requests)):
        raise RuntimeError(f"{key} unexpected cloud requests: {requests}")
    shelf = current_shelf()
    books = json.loads((shelf / "library.json").read_text())["books"]
    by_id = {row["id"]: row for row in books}
    if len(books) != 2 or set(by_id) != {digest, shared_digest}:
        raise RuntimeError(f"{key} unexpected local shelf after system sharing: {list(by_id)}")
    stored = by_id[digest]
    if ((shelf / stored["filename"]).read_bytes() != sample.read_bytes() or
            (shelf / by_id[shared_digest]["filename"]).read_bytes() != shared_bytes):
        raise RuntimeError(f"{key} local originals changed after sharing")
    ledger = json.loads((shelf / "CloudReading" / (identity["accountId"] + "-v1.json")).read_text())
    position = 75 if keep else 230
    if (stored["sourcePosition"] != {"chapter": 0, "offset": position} or
            stored.get("location") is not None or stored.get("readingPageCount") is not None or ledger["pending"] or
            ledger["remote"]["conflicts"] or ledger["remote"]["progress"][book_id]["anchor"] != anchor(position) or
            ledger["remote"]["books"][shared_id]["hasOriginal"]):
        raise RuntimeError(f"{key} local and cloud positions did not converge at {position}")
    print(f"APPLE_PROGRESS_REVIEW_PASS {key} offset={position} candidates=2,3 submissions=2", flush=True)
    print(f"APPLE_CLOUD_SHARE_REVIEW_PASS {key} sha256={shared_digest} extra_requests=0", flush=True)
