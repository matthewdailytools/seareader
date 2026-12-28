"""Loopback fixtures for native account, original file, reading and bookmark tests."""

from http.server import BaseHTTPRequestHandler, HTTPServer
import hashlib
import json
from pathlib import Path
from threading import Thread
from urllib.parse import parse_qs, urlsplit
import uuid
import time

import verify_apple_multilingual as qa


def run_account_test(device, key, plan, work, fixture, identity, test, environment):
    log = work / f"{key}.log"
    with HTTPServer(("127.0.0.1", 0), fixture) as server:
        variables = {"SEAREADER_REVIEW_FIXTURE_PORT": str(server.server_port), **environment}
        if identity is not None:
            variables["SEAREADER_REVIEW_FIXTURE_ACCOUNT"] = identity["accountId"]
        test_plan = qa.test_plan_with_environment(plan, key, variables)
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            qa.recorded_run([
                "xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
                "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                "-collect-test-diagnostics", "never", "-resultBundlePath", str(work / f"{key}.xcresult"),
                f"-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/{test}",
            ], log, label=key)
        finally:
            server.shutdown()
            thread.join()
    return log


def verify_fixed_resume(device, key, app, plan, sample, work):
    qa.sim("install", device, str(app))
    identity = dict(accountId=str(uuid.uuid4()), deviceId="simulator", email="reader@example.test")
    fixtures = work / "native/ios/Tests/Fixtures"
    books, progress, originals, requests = [], [], {}, []
    digests = {}
    for filename, anchor in [("mobile-duplicate-page-labels.pdf", dict(type="pdf", page=2)),
                             ("mobile-fixed-epub.epub", dict(type="epub", chapter=1, offset=0))]:
        data = (fixtures / filename).read_bytes()
        fmt = anchor["type"]
        digest = hashlib.sha256(data).hexdigest()
        book_id = f"{fmt}:{digest}"
        digests[f"SEAREADER_RESUME_{fmt.upper()}"] = digest
        originals[f"/api/v1/books/{book_id}/original"] = data
        books.append(dict(id=book_id, bookId=book_id, rev=1, title=f"Chart {fmt.upper()}", author="",
                          format=fmt, sha256=digest, hasOriginal=True))
        # No server percentage. The downloaded document determines the physical page count.
        progress.append(dict(id=book_id, bookId=book_id, rev=1, anchor=anchor))

    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def log_request(self, code="-", size="-"):
            requests.append((self.command, self.path, code))

        def do_GET(self):
            if self.headers.get("Cookie") != "__Host-seareader=" + "a" * 64:
                return self.send_error(401)
            if self.path == "/api/v1/me":
                payload = json.dumps(identity).encode()
            elif self.path == "/api/v1/sync/snapshot":
                payload = json.dumps(dict(books=books, progress=progress, conflicts=[], bookmarks=[], cursor=1)).encode()
            elif self.path == "/api/v1/sync/pull?cursor=1":
                payload = json.dumps(dict(changes=[], cursor=1, hasMore=False)).encode()
            elif self.path in originals:
                payload = originals[self.path]
            else:
                return self.send_error(404)
            self.send_response(200)
            if self.path in originals:
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("X-Content-SHA256", hashlib.sha256(payload).hexdigest())
            else:
                self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    log = run_account_test(device, key, plan, work, Fixture, identity, "testFixedResumeFromShelf", digests)
    if any(verb != "GET" or code != 200 for verb, _, code in requests):
        raise RuntimeError(f"{key} unexpected transfer request: {requests}")
    if [path for _, path, _ in requests if path in originals] != list(originals):
        raise RuntimeError(f"{key} expected exactly one transfer per original: {requests}")
    shelf = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    local = json.loads((shelf / "library.json").read_text())["books"]
    if len(local) != 2:
        raise RuntimeError(f"{key} expected two local copies")
    for book, original in zip(books, originals.values(), strict=True):
        row, = [item for item in local if item["id"] == book["sha256"]]
        if (row["location"], row["readingPageCount"], row["sourcePosition"]["chapter"]) != (1, 2, 1):
            raise RuntimeError(f"{key} wrong physical position in {book['format']}")
        if (shelf / row["filename"]).read_bytes() != original:
            raise RuntimeError(f"{key} original changed after reading")
        if f"APPLE_FIXED_RESUME_PASS {book['format'].upper()}" not in log.read_text():
            raise RuntimeError(f"{key} missing {book['format']} resume result")
    print(f"{key} PDF and fixed EPUB cold resume cards and readers on page 2 of 2", flush=True)


def verify_original_download(device, key, app, plan, sample, work, *, browse=False, integrated=False, large_text=False):
    qa.sim("install", device, str(app))
    identity = dict(accountId=str(uuid.uuid4()), deviceId="simulator", email="reader@example.test")
    original = sample.read_bytes()
    selected = hashlib.sha256(original).hexdigest()
    cancelled = hashlib.sha256(original + b"\nEarlier edition.").hexdigest()
    title = "Harbor · 海港 · 港の本 · 항구 · الميناء" if integrated else sample.stem
    books = [dict(id=f"txt:{digest}", bookId=f"txt:{digest}", rev=1, title=title,
                  author="Harbor QA · 海港 · ميناء" if integrated else "", format="txt",
                  sha256=digest, hasOriginal=True) for digest in (cancelled, selected)]
    path = f"/api/v1/books/txt:{selected}/original"
    failures = ["quota_exceeded", "upload_in_progress"] if browse else []
    pending_failures = iter(failures)
    if not browse and not integrated:
        # Put the same-titled editions in the middle even after localized sorting.
        for prefix in ("Archive", "Zephyr"):
            for index in range(12):
                title = f"{prefix} {index + 1:02d}"
                digest = hashlib.sha256(title.encode()).hexdigest()
                books.append(dict(id=f"txt:{digest}", bookId=f"txt:{digest}", rev=1, title=title, author="",
                                  format="txt", sha256=digest, hasOriginal=False))
    earlier = books[0]["id"]
    position = dict(id=earlier, bookId=earlier, rev=1, percent=37.5,
                    anchor=dict(type="txt", offset=46, encoding="utf-8"))
    if integrated:
        # Simulate a peer whose most recent reading timestamp is newer than this device's import time.
        position["lastReadingAt"] = time.time_ns() // 1_000_000 + 3_600_000
    marks = [dict(id=key, bookId=earlier, rev=1, label=label, anchor=dict(type="txt", offset=offset, encoding="utf-8"))
             for key, label, offset in [("a", "", 83), ("z", "海港 · 항구 · ميناء", 23)]]
    requests = []

    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def log_request(self, code="-", size="-"):
            requests.append((self.command, urlsplit(self.path).path, code))

        def do_GET(self):
            url = urlsplit(self.path)
            if self.headers.get("Cookie") != "__Host-seareader=" + "a" * 64:
                return self.send_error(401)
            if url.path == "/api/v1/me":
                data = identity
            elif url.path == "/api/v1/sync/snapshot":
                first = not any(route == url.path for _, route, _ in requests)
                if browse and sum(route == url.path for _, route, _ in requests) == 2:
                    shelf = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
                    try:
                        books_on_disk = json.loads((shelf / "library.json").read_text())["books"]
                        if len(books_on_disk) != 1:
                            raise ValueError
                        book = books_on_disk[0]
                        filename = book["filename"]
                        target = shelf / filename
                        if (book["id"] != selected or not isinstance(filename, str) or not filename or Path(filename).name != filename
                                or target.is_symlink() or not target.is_file() or target.read_bytes() != original):
                            raise ValueError
                        corrupted = bytes([original[0] ^ 1]) + original[1:]
                        target.write_bytes(corrupted)
                    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError):
                        self.send_error(500)
                        return
                data = (dict(books=[], progress=[], conflicts=[], bookmarks=[], cursor=0) if browse and first else
                        dict(books=books, progress=[position], conflicts=[], bookmarks=marks, cursor=1))
            elif url.path == "/api/v1/sync/pull" and parse_qs(url.query).get("cursor") == ["1"]:
                changes = [dict(kind="book", id=books[1]["id"], entity=books[1])] if books[1]["rev"] > 1 else []
                data = dict(changes=changes, cursor=books[1]["rev"], hasMore=False)
            elif integrated and url.path == "/api/v1/sync/conflict-history":
                query = parse_qs(url.query)
                if query.get("bookId") != [earlier]:
                    return self.respond(dict(entries=[], cursor="", hasMore=False))
                archived = time.time_ns() // 1_000_000
                candidate = dict(id="history-peer", bookId=earlier, rev=1,
                                 anchor=dict(type="txt", offset=83, encoding="utf-8"),
                                 percent=52.5, deviceName="Other phone", createdAt=archived)
                entry = dict(id="fixture-history", kind="progress", accepted=position,
                             candidates=[candidate], selectedCandidateId=None, archivedAt=archived)
                data = dict(entries=[entry], cursor=entry["id"], hasMore=False)
            elif url.path == path and books[1]["hasOriginal"]:
                data = original
            else:
                return self.send_error(404)
            self.respond(data)

        def do_DELETE(self):
            if self.headers.get("Cookie") != "__Host-seareader=" + "a" * 64:
                return self.send_error(401)
            if self.path != path + "/revisions/1" or books[1]["rev"] != 1:
                return self.send_error(409)
            books[1].update(rev=2, hasOriginal=False)
            self.respond(dict(book=books[1]))

        def do_PUT(self):
            if self.headers.get("Cookie") != "__Host-seareader=" + "a" * 64:
                return self.send_error(401)
            if self.path != path or books[1]["rev"] != 2 or self.rfile.read(int(self.headers["Content-Length"])) != original:
                return self.send_error(409)
            if failure := next(pending_failures, None):
                return self.respond(dict(error=failure), 409)
            books[1].update(rev=3, hasOriginal=True)
            self.respond(dict(book=books[1]))

        def respond(self, data, status=200):
            payload = data if isinstance(data, bytes) else json.dumps(data).encode()
            self.send_response(status)
            if isinstance(data, bytes):
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("X-Content-SHA256", selected)
            else:
                self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    try:
        log = run_account_test(device, key, plan, work, Fixture, identity,
            "testIntegratedCloudQueueLargeText" if large_text else "testIntegratedCloudShelf" if integrated else "testConfirmOriginalDownload", {
                "SEAREADER_DOWNLOAD_SHA256": selected, "SEAREADER_DOWNLOAD_CANCEL_SHA256": cancelled,
                "SEAREADER_BROWSE_FIRST": "1" if browse else "0",
                **({"SEAREADER_INTEGRATED_SHA256": selected} if integrated else {}),
            })
    except RuntimeError:
        print(f"{key} original requests: {requests}", flush=True)
        raise
    if integrated:
        transfer_requests = [(method, route, code) for method, route, code in requests if "/original" in route]
        if large_text:
            if transfer_requests or any(method != "GET" for method, _, _ in requests) or "APPLE_INTEGRATED_LARGE_QUEUE_PASS" not in log.read_text():
                raise RuntimeError(f"{key} large-text queue must remain read-only: {requests}")
            if ("GET", "/api/v1/sync/conflict-history", 200) not in requests:
                raise RuntimeError(f"{key} large-text history did not read the archived record: {requests}")
            print(f"{key} large-text queue verified version labels and read-only filtering", flush=True)
            return
        if transfer_requests != [("GET", path, 200)] or "APPLE_INTEGRATED_CLOUD_SHELF_PASS" not in log.read_text():
            raise RuntimeError(f"{key} integrated shelf did not transfer precisely the confirmed edition: {requests}")
        if any(method != "GET" for method, _, _ in requests):
            raise RuntimeError(f"{key} read-only shelf sent unexpected writes: {requests}")
        if ("GET", "/api/v1/sync/conflict-history", 200) not in requests:
            raise RuntimeError(f"{key} history page did not read the archived record: {requests}")
        shelf = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
        book, = json.loads((shelf / "library.json").read_text())["books"]
        if book["id"] != selected or (shelf / book["filename"]).read_bytes() != original:
            raise RuntimeError(f"{key} integrated shelf original did not match")
        print(f"{key} integrated library verified both editions and exactly one download {selected}", flush=True)
        return
    expected = [("GET", route, 200) for route in ("/api/v1/me", "/api/v1/sync/snapshot", "/api/v1/sync/pull", path)]
    if browse:
        expected.insert(1, ("GET", "/api/v1/sync/snapshot", 200))
        expected.extend([("GET", "/api/v1/sync/snapshot", 200), ("GET", "/api/v1/sync/pull", 200), ("GET", path, 200)])
        if "APPLE_CLOUD_REPAIR_PASS" not in log.read_text():
            raise RuntimeError(f"{key} did not repair the original download")
        if "APPLE_CLOUD_BROWSE_FIRST" not in log.read_text():
            raise RuntimeError(f"{key} did not browse before syncing")
        if "APPLE_CLOUD_UPLOAD_RETRY_PASS" not in log.read_text():
            raise RuntimeError(f"{key} did not verify quota and transfer-in-progress recovery")
    expected.extend([("GET", "/api/v1/sync/pull", 200), ("DELETE", path + "/revisions/1", 200)])
    for status in [409] * len(failures) + [200]:
        expected.extend([("GET", "/api/v1/sync/pull", 200), ("PUT", path, status)])
    output = log.read_text()
    if "APPLE_CLOUD_EXPANDED_PASS" not in output:
        raise RuntimeError(f"{key} did not show both actions after download")
    if not browse and "APPLE_CLOUD_LONG_SHELF_PASS" not in output:
        raise RuntimeError(f"{key} did not reach the initially offscreen editions")
    for resumed in ("false", "true"):
        if f"APPLE_CLOUD_SHELF_RETURN_PASS resuming={resumed}" not in output:
            raise RuntimeError(f"{key} did not return to the selected edition after reading (resuming={resumed})")
    if requests != expected or any(flag not in output for flag in ("APPLE_CLOUD_SHELF_PASS", "APPLE_CLOUD_READ_PASS", "APPLE_CLOUD_DOWNLOAD_PASS")):
        raise RuntimeError(f"{key} unexpected original requests: {requests}")
    shelf = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    book, = json.loads((shelf / "library.json").read_text())["books"]
    if book["id"] != selected or book["title"] != sample.stem or (shelf / book["filename"]).read_bytes() != original:
        raise RuntimeError(f"{key} did not import the confirmed edition")
    chapter = original.index(b"Chapter 2: The Return")
    if book["sourcePosition"]["offset"] != chapter:
        raise RuntimeError(f"{key} expected chapter 2 at {chapter}, got {book['sourcePosition']['offset']} after returning")
    if browse:
        ledger = json.loads((shelf / "CloudReading" / (identity["accountId"] + "-v1.json")).read_text())
        if ledger["remote"]["cursor"] != 0 or list(ledger["remote"]["books"]) != [books[1]["id"]]:
            raise RuntimeError(f"{key} consumed another title or the account cursor before sync")
        print(f"{key} browsed empty then populated cloud library, kept cursor 0 and the selected edition only", flush=True)
    print(f"{key} cancelled {cancelled[:8]}, downloaded, removed, read locally, reuploaded and resumed chapter 2 for {selected}", flush=True)


def verify_session_recovery(device, key, app, plan, sample, work, *, previous=None):
    qa.prepare_shelf_fixtures(device, key, previous[0] if previous else app, [sample])
    identity = dict(accountId=str(uuid.uuid4()), deviceId="simulator", email="reader@example.test")
    peer = "22222222-2222-4222-8222-000000000001"
    stale = "33333333-3333-4333-8333-000000000001"
    online = key in ("ipad", "iphone-se-restored")
    outcome = "restored" if online else "unavailable"
    requests = []
    seeding = previous is not None

    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def reply(self, status, data):
            # Require the dedicated simulator fixture, even when simulating an outage.
            if (self.headers.get("Cookie") != "__Host-seareader=" + "a" * 64 or
                    self.headers.get("X-SeaReader-Device") != identity["deviceId"]):
                status, data = 401, {"error": "unauthenticated"}
            requests.append((self.command, self.path, status))
            payload = json.dumps(data).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def do_GET(self):
            if online and self.path == "/api/v1/devices":
                rows = [
                    dict(id=identity["deviceId"], name="iPad QA", isCurrent=True, createdAt=1, lastSeenAt=1700000000000),
                    dict(id="11111111-1111-4111-8111-000000000001", name="Remote QA", isCurrent=False,
                         createdAt=1660000000001, lastSeenAt=1690000000000),
                    dict(id=peer, name="Remote QA", isCurrent=False, createdAt=1660000000000, lastSeenAt=1690000000000),
                    dict(id=stale, name="Remote QA", isCurrent=False,
                         createdAt=1670000000000, lastSeenAt=1680000000000),
                ]
                if ("DELETE", f"/api/v1/devices/{peer}", 200) in requests:
                    rows = [row for row in rows if row["id"] != peer]
                # The first 404 is a route failure. Only the second coincides with sign-out.
                if requests.count(("DELETE", f"/api/v1/devices/{stale}", 404)) == 2:
                    rows = [row for row in rows if row["id"] != stale]
                self.reply(200, {"devices": rows})
            elif self.path == "/api/v1/me" and (seeding or (online and requests)):
                self.reply(200, identity)
            else:
                self.reply(503, {"error": "service_unavailable"})

        def do_DELETE(self):
            if online and self.path == f"/api/v1/devices/{stale}":
                self.reply(404, {"error": "not_found"})
            else:
                self.reply(200 if online and self.path == f"/api/v1/devices/{peer}" else 404, {})

        def do_POST(self):
            self.reply(200 if online else 503, {} if online else {"error": "service_unavailable"})

    environment = {"SEAREADER_RECOVERY_OUTCOME": outcome}
    if previous:
        previous_app, previous_plan = previous
        seed = run_account_test(device, f"{key}-seed", previous_plan, work, Fixture, identity,
                                "testColdStartSessionRecovery", {"SEAREADER_RECOVERY_OUTCOME": "seed"})
        if requests != [("GET", "/api/v1/me", 200)] or "APPLE_CLOUD_RECOVERY_PASS seed" not in seed.read_text():
            raise RuntimeError(f"{key} did not establish the previous app session: {requests}")
        old_hash = qa.installed_executable_hash(device, previous_app)
        seeding = False
        requests.clear()
        qa.sim("install", device, str(app))
        new_hash = qa.installed_executable_hash(device, app)
        if new_hash == old_hash:
            raise RuntimeError("Session upgrade requires a different replacement executable")
        print(f"{key} session upgrade executable SHA-256 {old_hash} → {new_hash}", flush=True)
        environment["SEAREADER_RECOVERY_UPGRADE"] = "1"

    log = run_account_test(device, key, plan, work, Fixture, None if previous else identity,
                           "testColdStartSessionRecovery", environment)
    qa.installed_executable_hash(device, app)
    final = 200 if online else 503
    expected = [("GET", "/api/v1/me", 503), ("GET", "/api/v1/me", final)]
    if online:
        expected.extend([("GET", "/api/v1/devices", 200), ("DELETE", f"/api/v1/devices/{peer}", 200)])
        expected.extend([("DELETE", f"/api/v1/devices/{stale}", 404), ("GET", "/api/v1/devices", 200)] * 2)
        expected.append(("GET", "/api/v1/devices", 200))
    expected.append(("POST", "/api/v1/auth/logout", final))
    if requests != expected or f"APPLE_CLOUD_RECOVERY_PASS {outcome}" not in log.read_text():
        raise RuntimeError(f"{key} unexpected session recovery: {requests}")
    shelf = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data")) / "Library/Application Support/SeaReader"
    book, = json.loads((shelf / "library.json").read_text())["books"]
    if book["id"] != hashlib.sha256(sample.read_bytes()).hexdigest() or (shelf / book["filename"]).read_bytes() != sample.read_bytes():
        raise RuntimeError(f"{key} session recovery altered the local book")
    print(f"{key} verified {outcome} session, sign-out, relaunch and original SHA-256", flush=True)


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


def verify_bookmark_review(device, key, app, plan, sample, work):
    """Review two pairs with identical labels, leaving the other choice in each pair pending."""
    qa.prepare_shelf_fixtures(device, key, app, [sample])
    print(f"{key} installed executable SHA-256 {qa.installed_executable_hash(device, app)}", flush=True)

    def current_shelf():
        root = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data"))
        return root / "Library/Application Support/SeaReader"

    original = sample.read_bytes()
    digest = hashlib.sha256(original).hexdigest()
    book_id = f"txt:{digest}"
    identity = dict(accountId=str(uuid.uuid4()), deviceId="simulator", email="reader@example.test")
    label = "Shared bookmark"
    offsets = (14, 21, 32, 39, 46)
    anchors = {n: dict(type="txt", offset=n, encoding="utf-8") for n in offsets}

    # SeaReaderCloudAnchor.bookmarkID hashes the compact JSON key as a string in a second array.
    def bookmark_id(offset):
        anchor_key = json.dumps(["txt", offset, "utf-8"], separators=(",", ":"))
        envelope = json.dumps([book_id, anchor_key], separators=(",", ":")).encode()
        return hashlib.sha256(envelope).hexdigest()[:32]

    ids = {n: bookmark_id(n) for n in offsets}
    shelf = current_shelf()
    index = shelf / "library.json"
    library = json.loads(index.read_text())
    local = library["books"][0]
    # 14/21 were removed remotely, 32/39 were removed locally, and 46 is still in sync.
    marks = {n: dict(id=str(uuid.uuid4()).upper(), chapter=0, offset=n, note=label) for n in (14, 21, 46)}
    # These two short labels collide even though the full local notes differ.
    long_label = (label + " ") * 14 + label + "."
    assert len(long_label) == 240
    for n in (14, 21):
        marks[n]["note"] = f"{long_label} Local tail {n}"
    local.update(opened=100, location=1, readingPageCount=19, sourcePosition=dict(chapter=0, offset=21),
                 marks=list(marks.values()))
    index.write_text(json.dumps(library))
    book = dict(id=book_id, bookId=book_id, rev=1, title=local["title"], author=local["author"],
                format="txt", sha256=digest, hasOriginal=False)
    progress = dict(id=book_id, bookId=book_id, rev=1, anchor=anchors[21], percent=2 / 19 * 100)
    remote_marks = {ids[n]: dict(id=ids[n], bookId=book_id, rev=2, anchor=anchors[n], label=label)
                    for n in (32, 39, 46)}
    observed = {ids[n]: dict(id=mark["id"], anchor=anchors[n], label=mark["note"][:240]) for n, mark in marks.items()}
    cursor = 12
    books = {book_id: book}
    for fmt in ("txt", "epub"):
        other = hashlib.sha256(f"Other edition {fmt}".encode()).hexdigest()
        key_id = f"{fmt}:{other}"
        books[key_id] = dict(book, id=key_id, bookId=key_id, sha256=other, format=fmt)
    remote = dict(cursor=cursor, books=books, progress={book_id: progress}, conflicts={},
                  bookmarks=remote_marks, removedBooks=[], removedBookmarks=[ids[14], ids[21]])
    baseline = dict(title=book["title"], author=book["author"], bookmarks=observed,
                    progress=dict(position=local["sourcePosition"], anchor=anchors[21], percent=progress["percent"]))
    ledger = dict(remote=remote, observed={book_id: baseline}, pending=[], deletedBooks=[],
                  declinedBookmarks=[ids[n] for n in offsets[:4]])
    ledger_path = Path("CloudReading") / (identity["accountId"] + "-v1.json")
    (shelf / ledger_path).parent.mkdir(exist_ok=True)
    (shelf / ledger_path).write_text(json.dumps(ledger))

    requests, operations, changes = [], [], []
    pull = f"/api/v1/sync/pull?cursor={cursor}"
    push = "/api/v1/sync/push"

    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def log_request(self, code="-", size="-"):
            requests.append((self.command, self.path, code))

        def reply(self, data):
            payload = json.dumps(data).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def do_GET(self):
            if self.path == "/api/v1/me":
                self.reply(identity)
            elif self.path == pull:
                self.reply(dict(changes=changes, cursor=cursor + len(changes), hasMore=False))
            else:
                self.send_error(404)

        def do_POST(self):
            if self.path != push:
                return self.send_error(404)
            batch = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["operations"]
            operations.extend(batch)
            if len(batch) != 1 or len(operations) != 1:
                return self.send_error(400)
            op = batch[0]
            if not op.get("opId") or op != dict(opId=op["opId"], type="bookmark.delete", id=ids[32], baseRev=2):
                return self.send_error(400)
            changes.append(dict(kind="bookmark", id=ids[32], entity=None))
            self.reply(dict(results=[dict(opId=op["opId"], status="applied", rev=3, entity=None)]))

    run = f"{key}-bookmarks"
    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        test_plan = qa.test_plan_with_environment(plan, run, {
            "SEAREADER_REVIEW_FIXTURE_ACCOUNT": identity["accountId"],
            "SEAREADER_REVIEW_FIXTURE_PORT": str(server.server_port),
            "SEAREADER_BOOKMARK_EDITION": digest[:8],
            **{f"SEAREADER_BOOKMARK_ID_{n}": ids[n] for n in offsets[:4]},
        })
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            qa.recorded_run([
                "xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
                "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
                "-collect-test-diagnostics", "never", "-resultBundlePath", str(work / f"{run}.xcresult"),
                "-only-testing:SeaReaderMultilingualUITests/MobileCloudAccountTests/testBookmarkReview",
            ], work / f"{run}.log", label=run)
        except RuntimeError:
            print(f"{run} requests={requests} operations={operations}", flush=True)
            raise
        finally:
            server.shutdown()
            thread.join()

    # Reopening the app may restore its session. Only the two confirmations may sync.
    restore = ("GET", "/api/v1/me", 200)
    sync = [entry for entry in requests if entry != restore]
    if (requests[:1] != [restore] or sync != [("GET", pull, 200)] * 2 + [("POST", push, 200), ("GET", pull, 200)]
            or len(operations) != 1 or len(changes) != 1):
        raise RuntimeError(f"{key} unexpected bookmark requests: {requests}, operations: {operations}")
    shelf = current_shelf()
    books = json.loads((shelf / "library.json").read_text())["books"]
    if (len(books) != 1 or books[0]["id"] != digest or (shelf / books[0]["filename"]).read_bytes() != original):
        raise RuntimeError(f"{key} original changed during bookmark review")
    stored = books[0]
    if (stored.get("marks") != [marks[21], marks[46]] or
            any(stored.get(k) != local[k] for k in ("sourcePosition", "location", "readingPageCount", "opened"))):
        raise RuntimeError(f"{key} bookmark review changed another local record: {stored}")

    saved = json.loads((shelf / ledger_path).read_text())
    expected_local = {ids[n]: observed[ids[n]] for n in (21, 46)}
    expected_cloud = {ids[n]: remote_marks[ids[n]] for n in (39, 46)}
    state = saved["remote"]
    if ("Local tail" in json.dumps(saved) or saved["pending"] or saved.get("pendingChoice") or saved["deletedBooks"] or
            set(saved["declinedBookmarks"]) != {ids[21], ids[39]} or
            saved["observed"][book_id]["bookmarks"] != expected_local or
            saved["observed"][book_id]["progress"]["anchor"] != anchors[21] or
            state["cursor"] != cursor + 1 or state["books"] != remote["books"] or
            state["removedBooks"] or state["conflicts"] or state["progress"] != remote["progress"] or
            state["bookmarks"] != expected_cloud or set(state["removedBookmarks"]) != {ids[14], ids[21], ids[32]}):
        raise RuntimeError(f"{key} unexpected persisted bookmark decisions: {saved}")
    print(f"APPLE_BOOKMARK_REVIEW_PASS {key} local_deleted=14 cloud_deleted=32 pending=21,39 kept=46 pushes=1", flush=True)
