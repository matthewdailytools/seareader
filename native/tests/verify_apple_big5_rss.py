"""Verify the native Apple RSS-to-library flow on disposable simulators."""

import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread

import verify_apple_multilingual as qa


def verify(device, label, app, test_plan, data, work):
    command = [
        "xcodebuild", "test-without-building", "-xctestrun", str(test_plan),
        "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
        "-resultBundlePath", str(work / f"{device}.xcresult"),
        "-only-testing:SeaReaderMultilingualUITests/Big5SourceAcceptance/testRSSDownloadAndColdResume",
    ]
    log = work / f"{device}.log"
    qa.recorded_run(command, log, label=label)
    if "APPLE_MULTILINGUAL_RSS_BIG5_COLD_PASS" not in log.read_text():
        raise RuntimeError(f"{label} did not complete the cold reopen")
    container = Path(qa.sim("get_app_container", device, qa.BUNDLE_ID, "data"))
    matches = [path for path in (container / "Library/Application Support").rglob("*.txt")
               if path.read_bytes() == data]
    if len(matches) != 1:
        raise RuntimeError(f"{label} expected one surviving TXT copy, found {matches}")
    print(f"{label} release executable SHA-256 {qa.installed_executable_hash(device, app)}", flush=True)
    print(f"{label} managed TXT SHA-256 {hashlib.sha256(data).hexdigest()}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-18-1",
                        help="Simulator runtime ID for the selected devices")
    parser.add_argument("--device", choices=tuple(qa.DEVICES), action="append",
                        help="Test only the selected device profile. Repeat to choose several profiles.")
    parser.add_argument("--html-endpoint", action="store_true",
                        help="Serve the TXT at an HTML path with a generic binary response")
    args = parser.parse_args()
    book_path = "/download.html?edition=big5" if args.html_endpoint else "/zh-hant-big5.txt"
    response_type = "application/octet-stream" if args.html_endpoint else "text/plain"
    with TemporaryDirectory(prefix="seareader-apple-big5-rss-") as directory:
        work = Path(directory).resolve()
        ios, fixtures = qa.prepare_project(work)
        data = (fixtures / "zh-hant-big5.txt").read_bytes()

        class FixtureServer(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path == "/feed.xml":
                    payload = (
                        '<rss version="2.0"><channel><title>舊藏目錄</title>'
                        '<item><title>潮汐筆記</title>'
                        f'<enclosure url="http://127.0.0.1:{self.server.server_port}{book_path}"'
                        f' type="text/plain" length="{len(data)}"/></item></channel></rss>'
                    ).encode("big5")
                    media_type = r'application/rss+xml; comment="shelf; charset=utf-8"; charset="Bi\g5"'
                elif self.path == book_path:
                    payload, media_type = data, response_type
                else:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Type", media_type)
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

        app, test_plan = qa.build_for_testing(ios, work, "rss-big5")
        with ThreadingHTTPServer(("127.0.0.1", 0), FixtureServer) as server:
            settings = plistlib.loads(test_plan.read_bytes())
            environment = settings["SeaReaderMultilingualUITests"].setdefault("EnvironmentVariables", {})
            environment["SEAREADER_BIG5_RSS_URL"] = f"http://127.0.0.1:{server.server_port}/feed.xml"
            test_plan.write_bytes(plistlib.dumps(settings))
            thread = Thread(target=server.serve_forever)
            thread.start()
            try:
                for device in args.device or qa.DEVICES:
                    label, device_type = qa.DEVICES[device]
                    with qa.booted_simulator(f"SeaReader Big5 RSS QA {label}", device_type, args.runtime) as device:
                        verify(device, label, app, test_plan, data, work)
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = qa.ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
