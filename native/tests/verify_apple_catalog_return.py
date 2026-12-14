"""Verify Apple OPDS route return using real HTTP and disposable simulators."""

import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Event, Thread

import verify_apple_multilingual as qa


class CatalogHandler(BaseHTTPRequestHandler):
    ledger = b"The blue lantern marks the tide ledger.\n"
    direct = b"The brass compass marks the outer pier.\n"

    def do_GET(self):
        self.server.requests.append(self.path)
        if self.path == "/release-ledger":
            self.server.ledger_ready.set()
            self.send_payload(b"ok", "text/plain")
            return
        if self.path in {"/ledger.txt", "/direct.txt", "/recover.txt", "/cancel.txt", "/leave.txt"}:
            if self.path == "/recover.txt" and self.server.requests.count(self.path) == 1:
                self.send_error(503)
                return
            if self.path == "/ledger.txt" and not self.server.ledger_ready.wait(timeout=40):
                self.send_error(408)
                return
            if self.path in {"/cancel.txt", "/leave.txt"}:
                if not self.server.left_catalog.wait(timeout=40):
                    self.send_error(408)
                    return
            data = {"/ledger.txt": self.ledger, "/direct.txt": self.direct}.get(
                self.path, f"Queued only: {self.path}".encode())
            try:
                self.send_payload(data, "text/plain")
            except (BrokenPipeError, ConnectionResetError):
                if self.path != "/cancel.txt":
                    raise
            return
        if self.path == "/next":
            self.server.left_catalog.set()
        title, entries = {
            "/catalog": ("Harbor Catalog", self.parent_entries),
            "/child/31": ("Harbor Child 31", self.child_entries),
            "/next": ("Harbor Catalog Next", ""),
        }.get(self.path, (None, ""))
        if title is None:
            self.send_error(404)
            return
        data = f'<feed xmlns="http://www.w3.org/2005/Atom"><title>{title}</title>{entries}</feed>'.encode()
        self.send_payload(data, "application/atom+xml")

    def send_payload(self, data, content_type):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    parent_entries = (
        '<entry><title>Harbor Volumes</title>'
        '<link href="/child/alternate" title="Other Volume" type="application/atom+xml"/></entry>'
        '<entry><title>Harbor Volumes</title>'
        + "".join(f'<link href="/child/{n}" title="Open Volume {n:02}" type="application/atom+xml"/>' for n in range(40))
        + '</entry><link rel="next" href="/next" type="application/atom+xml"/>'
    )
    child_entries = (
        "".join(f"<entry><title>Reference {i}</title></entry>" for i in range(20))
        + "".join(f'<entry><title>Harbor {name}</title><link rel="http://opds-spec.org/acquisition" '
                  f'href="/{name.lower()}.txt" title="Get {name}" type="text/plain"/></entry>'
                  for name in ("Ledger", "Direct", "Recover", "Cancel", "Leave"))
    )


def verify(device, label, app, test_plan, work):
    qa.sim("install", device, str(app))
    digest = qa.installed_executable_hash(device, app)
    print(f"{label} installed executable SHA-256 {digest}", flush=True)
    log = work / f"{device}.log"
    qa.recorded_run([
        "xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
        "-destination", f"platform=iOS Simulator,id={device}",
        "-parallel-testing-enabled", "NO", "-collect-test-diagnostics", "never",
        "-resultBundlePath", str(work / f"{device}.xcresult"),
        "-only-testing:SeaReaderMultilingualUITests/CatalogReturnAcceptance",
    ], log, label=label)
    milestones = [line for line in log.read_text().splitlines() if line.startswith("APPLE_CATALOG_RETURN_")]
    for milestone in milestones:
        print(f"{label} {milestone}", flush=True)
    if not {"APPLE_CATALOG_RETURN_COMPLETE", "APPLE_CATALOG_RETURN_DOWNLOADS"} <= set(milestones):
        raise RuntimeError(f"{label} did not complete catalog returns and download actions")
    container = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data"))
    library = container / "Library/Application Support/SeaReader"
    books = json.loads((library / "library.json").read_bytes())["books"]
    expected = {hashlib.sha256(data).hexdigest() for data in (CatalogHandler.ledger, CatalogHandler.direct)}
    if len(books) != 2 or {book["id"] for book in books} != expected:
        raise RuntimeError(f"{label} unexpected imports after queue cleanup: {books}")
    for book in books:
        if hashlib.sha256((library / book["filename"]).read_bytes()).hexdigest() != book["id"]:
            raise RuntimeError(f"{label} missing independent library copy of {book['filename']}")
    jobs = json.loads((library / "sources/sources.json").read_bytes())["jobs"]
    if len(jobs) != 1 or jobs[0]["state"] != "已取消" or jobs[0]["name"] != "cancel.txt":
        raise RuntimeError(f"{label} unexpected final queue: {jobs}")
    print(f"{label} verified managed TXT SHA-256 {sorted(expected)}", flush=True)


def verify_devices(app, test_plan, work, selection, runtime):
    with ThreadingHTTPServer(("127.0.0.1", 0), CatalogHandler) as server:
        server.requests = []
        url = f"http://127.0.0.1:{server.server_port}/catalog"
        test_plan = qa.test_plan_with_environment(test_plan, "catalog-return", {"SEAREADER_OPDS_RETURN_URL": url})
        thread = Thread(target=server.serve_forever)
        thread.start()
        try:
            for kind in selection:
                label, device_type = qa.DEVICES[kind]
                server.requests.clear()
                server.ledger_ready = Event()
                server.left_catalog = Event()
                with qa.booted_simulator(f"SeaReader OPDS Return QA {label}", device_type, runtime) as device:
                    try:
                        verify(device, label, app, test_plan, work)
                    finally:
                        server.ledger_ready.set()
                        server.left_catalog.set()
                        print(f"{label} OPDS requests: {server.requests}", flush=True)
                if not (server.requests[:1] == ["/catalog"] and server.requests.count("/child/31") >= 2
                        and server.requests[-1:] == ["/next"]):
                    raise RuntimeError(f"{label} did not visit the exact child route and next page")
                for name, count in [("ledger", 1), ("direct", 1), ("cancel", 1), ("leave", 1), ("recover", 2)]:
                    if server.requests.count(f"/{name}.txt") != count:
                        raise RuntimeError(f"{label} expected {count} requests for {name}")
        finally:
            server.shutdown()
            thread.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", *qa.DEVICES), action="append")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1")
    args = parser.parse_args()
    selection = ("iphone", "ipad") if not args.device or "both" in args.device else args.device
    with TemporaryDirectory(prefix="seareader-apple-catalog-return-") as directory:
        work = Path(directory).resolve()
        ios, _ = qa.prepare_project(work)
        app, test_plan = qa.build_for_testing(ios, work, "catalog-return")
        verify_devices(app, test_plan, work, selection, args.runtime)


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = qa.ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
