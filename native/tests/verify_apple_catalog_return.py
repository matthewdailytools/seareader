"""Verify Apple OPDS route return using real HTTP and disposable simulators."""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread

import verify_apple_multilingual as qa


class CatalogHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        title, entries = {
            "/catalog": ("Harbor Catalog", self.parent_entries),
            "/child/31": ("Harbor Child 31", ""),
            "/next": ("Harbor Catalog Next", ""),
        }.get(self.path, (None, ""))
        if title is None:
            self.send_error(404)
            return
        self.server.requests.append(self.path)
        data = f'<feed xmlns="http://www.w3.org/2005/Atom"><title>{title}</title>{entries}</feed>'.encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/atom+xml")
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
    if "APPLE_CATALOG_RETURN_COMPLETE" not in milestones:
        raise RuntimeError(f"{label} did not complete subscription, child and pagination returns")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", "iphone", "ipad"), default="both")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1")
    args = parser.parse_args()
    selection = ("iphone", "ipad") if args.device == "both" else (args.device,)
    with TemporaryDirectory(prefix="seareader-apple-catalog-return-") as directory:
        work = Path(directory).resolve()
        ios, _ = qa.prepare_project(work)
        app, test_plan = qa.build_for_testing(ios, work, "catalog-return")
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
                    with qa.booted_simulator(f"SeaReader OPDS Return QA {label}", device_type, args.runtime) as device:
                        try:
                            verify(device, label, app, test_plan, work)
                        finally:
                            print(f"{label} OPDS requests: {server.requests}", flush=True)
                    if not (server.requests[:1] == ["/catalog"] and server.requests.count("/child/31") >= 2
                            and server.requests[-1:] == ["/next"]):
                        raise RuntimeError(f"{label} did not visit the exact child route and next page")
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = qa.ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
