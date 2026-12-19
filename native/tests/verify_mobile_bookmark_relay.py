"""Run both native sync engines on one temporary HTTPS Worker and D1 database."""

import argparse
import base64
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import ssl
import subprocess
import sys
import time
from urllib.parse import parse_qs, urlencode, urlsplit

import verify_apple_multilingual as apple

ROOT = Path(__file__).resolve().parents[2]
TESTS = ROOT / "native/tests"


def issue_session(origin, cert, device):
    # Reuse the Windows test provider. Never follow the public AuthKit URL or use .dev.vars.
    tls = ssl.create_default_context(cafile=str(cert))

    def call(path, expected, data=None, cookie=None):
        if not path.startswith("/") or path.startswith("//"):
            raise ValueError("Invalid fixture path")
        conn = http.client.HTTPSConnection("127.0.0.1", urlsplit(origin).port, context=tls, timeout=15)
        headers = {"Origin": origin, "Content-Type": "application/json"}
        if cookie:
            headers["Cookie"] = cookie
        try:
            conn.request("GET" if data is None else "POST", path, json.dumps(data) if data else None, headers)
            response = conn.getresponse()
            body = response.read()
            if response.status != expected:
                raise RuntimeError(f"{path.partition('?')[0]} returned {response.status}, expected {expected}")
            return response.headers, body
        finally:
            conn.close()

    verifier = secrets.token_urlsafe(32)
    digest = hashlib.sha256(verifier.encode()).digest()
    _, body = call("/api/v1/auth/native/start", 200, {
        "locale": "en", "deviceName": device,
        "codeChallenge": base64.urlsafe_b64encode(digest).decode().rstrip("="),
    })
    flow = json.loads(body)
    redeem = {"flowId": flow["flowId"], "codeVerifier": verifier}
    call("/api/v1/auth/native/redeem", 202, redeem)

    def open_page():
        browser, _ = call(flow["browserUrl"].removeprefix(origin), 302)
        authorize = urlsplit(browser["Location"])
        if authorize.hostname != "api.workos.com":
            raise RuntimeError("Unexpected test authorization host")
        return authorize.query, browser["Set-Cookie"].split(";")[0]

    def interrupt(attempt, expected):
        query, cookie = attempt
        state, = parse_qs(query)["state"]
        params = urlencode({"state": state, "code": "synthetic-unavailable"})
        result, _ = call("/auth/callback?" + params, 303, cookie=cookie)
        if result["Location"] != "/auth/native/result?locale=en&status=" + expected:
            raise RuntimeError("Unexpected interrupted handoff status")
        _, page = call(result["Location"], 200)
        if (b"Reopen sign-in page" in page) != (expected == "retry"):
            raise RuntimeError("Incorrect sign-in recovery instructions")
        call("/api/v1/auth/native/redeem", 202, redeem)

    # Keep the same app verifier. A late callback from an old tab cannot end the new attempt.
    first = open_page()
    interrupt(first, "retry")
    second = open_page()
    interrupt(first, "failed")
    interrupt(second, "retry")
    query, cookie = open_page()
    callback, _ = call("/__fixture/authorize?" + query, 302)
    result, _ = call(callback["Location"].removeprefix(origin), 303, cookie=cookie)
    if result["Location"] != "/auth/native/result?locale=en&status=success":
        raise RuntimeError("Test provider did not finish authorization")
    call(result["Location"], 200)
    headers, body = call("/api/v1/auth/native/redeem", 200, redeem)
    session = json.loads(body)
    token = re.fullmatch(r"__Host-seareader=([0-9a-f]{64})", headers["Set-Cookie"].split(";")[0])
    if not token:
        raise RuntimeError("Missing device session")
    call("/api/v1/auth/native/redeem", 410, redeem)
    print(f"MOBILE_RELAY_REOPEN_PASS {device}", flush=True)
    return dict(port=urlsplit(origin).port, token=token[1], email=session["account"]["email"],
                accountId=session["account"]["id"], deviceId=session["device"]["id"])


def clients(work, cert, apk):
    config = work / "apple.json"
    with apple.booted_simulator("SeaReader Bookmark Relay", apple.DEVICES["iphone"][1],
                                "com.apple.CoreSimulator.SimRuntime.iOS-18-1") as device:
        apple.sim("keychain", device, "add-root-cert", str(cert))
        android = [sys.executable, "-B", str(TESTS / "verify_android_multilingual.py"), "--device", "phone",
                   "--cloud-bookmark-relay", str(work / "android.json"), "--apk", str(apk)]
        ios = [str(ROOT / "native/ios/check.sh"), "-jobs", "4", "-destination", f"platform=iOS Simulator,id={device}",
               "-parallel-testing-enabled", "NO", "-only-testing:SeaReaderTests/MobileBookmarkRelayTests"]
        with (work / "ios.log").open("w+") as log, subprocess.Popen(android, cwd=ROOT) as peer:
            result = subprocess.run(ios, env=dict(os.environ, SEAREADER_RELAY_CONFIG=str(config)),
                                    stdout=log, stderr=subprocess.STDOUT, cwd=ROOT)
            log.seek(0)
            lines = [line.strip() for line in log if any(key in line for key in
                     ("error:", "APPLE_RELAY_", "APPLE_REVERSE_RELAY_", "Test Case ", "Executed ", "TEST FAILED", "TEST SUCCEEDED"))]
            for line in lines[-16:]:
                print(line, flush=True)
            result.check_returncode()
            for marker in ("APPLE_RELAY_PROGRESS_CONFLICT_PASS", "APPLE_RELAY_PASS", "APPLE_REVERSE_RELAY_PASS", "APPLE_RELAY_BIG5_PASS",
                           "APPLE_RELAY_VERTICAL_REPAIR_PASS", "APPLE_RELAY_VERTICAL_PASS", "APPLE_RELAY_PDF_PASS"):
                if not any(marker in line for line in lines):
                    raise RuntimeError(f"Missing iOS result {marker}")
            if peer.wait() != 0:
                raise RuntimeError("Android relay failed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    args = parser.parse_args()
    apk = args.apk.resolve(strict=True)
    work = Path(os.environ["SEAREADER_SCRATCH"]) / "bookmark-relay"
    site = work / "website"
    site.mkdir(parents=True)
    for name in ("package.json", "package-lock.json", "wrangler.jsonc"):
        shutil.copyfile(ROOT / "website" / name, site / name)
    for name in ("migrations", "worker"):
        shutil.copytree(ROOT / "website" / name, site / name)
    subprocess.run(["npm", "ci", "--include=dev", "--no-audit", "--no-fund", f"--logs-dir={work / 'npm-logs'}"],
                   cwd=site, check=True)
    key, cert, ready = (work / name for name in ("key.pem", "cert.pem", "origin"))
    subprocess.run(["openssl", "req", "-x509", "-nodes", "-newkey", "rsa:2048", "-sha256", "-days", "1",
                    "-subj", "/CN=127.0.0.1", "-addext", "subjectAltName=IP:127.0.0.1",
                    "-addext", "extendedKeyUsage=serverAuth", "-keyout", str(key), "-out", str(cert)],
                   stderr=subprocess.PIPE, check=True)
    with subprocess.Popen(["node", str(TESTS / "WindowsCloudWorker.mjs"), site, key, cert, ready, "--mobile-relay"],
                          cwd=work, stdin=subprocess.PIPE) as worker:
        try:
            for _ in range(300):
                if ready.exists() and ready.stat().st_size:
                    break
                if worker.poll() is not None:
                    raise RuntimeError("Local Worker stopped before startup")
                time.sleep(.1)
            origin = ready.read_text()
            if not re.fullmatch(r"https://127\.0\.0\.1:\d+", origin):
                raise RuntimeError("Invalid loopback origin")
            ios = issue_session(origin, cert, "iPhone")
            android = issue_session(origin, cert, "Android")
            if ios["accountId"] != android["accountId"] or ios["deviceId"] == android["deviceId"]:
                raise RuntimeError("Expected two sessions on the same account")
            print("MOBILE_RELAY_AUTH_PASS two devices on one temporary account", flush=True)
            (work / "apple.json").write_text(json.dumps(ios))
            (work / "android.json").write_text(json.dumps(dict(android, certificate=cert.read_text())))
            clients(work, cert, apk)
        finally:
            worker.stdin.close()
            worker.wait(timeout=30)
        if worker.returncode:
            raise RuntimeError("Worker shutdown failed")
    print("MOBILE_BOOKMARK_RELAY_PASS", flush=True)


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        sys.exit(subprocess.call([sys.executable, "-B", str(ROOT / "scripts/with-scratch.py"),
                                  sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
