"""Run both native sync engines on one temporary HTTPS Worker and D1 database."""

import argparse
from contextlib import ExitStack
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


def device_references(ids):
    if len(set(ids)) != len(ids):
        raise ValueError("Duplicate relay device IDs")
    return {key: hashlib.sha256(key.encode()).digest()[:6].hex("-", 2).upper() for key in ids}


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
        "locale": "en", "deviceName": "Relay",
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


def verify_revocation(cert, peers):
    """Exercise the local Worker after the native clients finish their last read."""
    owner, removed = peers["apple"], peers["android"]
    tls = ssl.create_default_context(cafile=str(cert))
    port = owner["port"]

    def call(peer, path, method="GET", expected=200, body=None):
        headers = {"Cookie": "__Host-seareader=" + peer["token"], "X-SeaReader-Device": peer["deviceId"],
                   "Origin": f"https://127.0.0.1:{port}", "Content-Type": "application/json"}
        conn = http.client.HTTPSConnection("127.0.0.1", port, context=tls, timeout=15)
        try:
            conn.request(method, "/api/v1/" + path, json.dumps(body) if body else None, headers)
            response = conn.getresponse()
            data = response.read()
            if response.status != expected:
                raise RuntimeError(f"Relay {method} {path.split('/')[0]}: expected {expected}, got {response.status}")
            return json.loads(data)
        finally:
            conn.close()

    def verify_remaining(active, snapshot):
        ids = {peer["deviceId"] for peer in active}
        for peer in active:
            rows = call(peer, "devices")["devices"]
            if (len(rows) != len(ids) or {row["id"] for row in rows} != ids or
                    any(row["name"] != "Relay" or row["isCurrent"] is not (row["id"] == peer["deviceId"])
                        for row in rows)):
                raise RuntimeError("Unexpected surviving relay devices")
            if call(peer, "sync/snapshot") != snapshot:
                raise RuntimeError("Relay snapshot diverged")

    active = list(peers.values())
    snapshot = call(owner, "sync/snapshot")
    books = snapshot["books"]
    if len(books) != 4 or len({row["id"] for row in books}) != 4 or snapshot["conflicts"]:
        raise RuntimeError("Incomplete relay library")
    verify_remaining(active, snapshot)
    progress, = [row for row in snapshot["progress"] if row["anchor"].get("encoding") == "big5"]
    if "desktopBook" in owner and (progress["bookId"] != owner["desktopBook"] or progress["anchor"]["offset"] != 68):
        raise RuntimeError("Incorrect final desktop handoff")
    target = "devices/" + removed["deviceId"]
    call(owner, target, "DELETE")
    active.remove(removed)
    call(owner, target, "DELETE", 404)
    for route in ("me", "devices", "sync/snapshot", "sync/pull"):
        call(removed, route, expected=401)
    book = progress["bookId"]
    operation = {"opId": secrets.token_hex(16), "type": "progress.set", "id": book, "baseRev": progress["rev"],
                 "value": {"bookId": book, "anchor": dict(progress["anchor"], offset=69)}}
    update = {"operations": [operation]}
    call(removed, "sync/push", "POST", 401, update)
    verify_remaining(active, snapshot)
    # Send the exact same write through a survivor to rule out a malformed operation.
    result, = call(owner, "sync/push", "POST", body=update)["results"]
    if (result["opId"] != operation["opId"] or result["status"] != "applied"
            or result["rev"] != progress["rev"] + 1):
        raise RuntimeError("Surviving session could not write")
    after = call(owner, "sync/snapshot")
    row, = [item for item in after["progress"] if item["bookId"] == book]
    if (row["anchor"] != operation["value"]["anchor"] or after["cursor"] != snapshot["cursor"] + 1 or
            any(after[key] != snapshot[key] for key in ("books", "bookmarks", "conflicts"))):
        raise RuntimeError("Unexpected relay data after revocation")
    verify_remaining(active, after)
    # A stored receipt must neither bypass revocation nor accept a different payload.
    call(removed, "sync/push", "POST", 401, update)
    changed = dict(operation, value={"bookId": book, "anchor": dict(progress["anchor"], offset=67)})
    rejected = {"opId": operation["opId"], "status": "rejected", "code": "operation_id_reused"}
    for peer in reversed(active):
        for request, receipt in ((update, result), ({"operations": [changed]}, rejected), (update, result)):
            if call(peer, "sync/push", "POST", body=request)["results"] != [receipt]:
                raise RuntimeError("Unexpected relay receipt for repeated or changed progress")
        verify_remaining(active, after)
    print(f"RELAY_RETRY_PASS {len(active)} survivors, unchanged snapshot and receipt", flush=True)
    while active:
        peer = active.pop()
        call(peer, "auth/logout", "POST", body={"logout": True})
        call(peer, "me", expected=401)
        verify_remaining(active, after)
    print(f"RELAY_REVOCATION_PASS {len(peers)} devices, stale write denied, survivor applied once", flush=True)


def build_desktop(work):
    dotnet = shutil.which("dotnet")
    if not dotnet:
        raise RuntimeError("Add a .NET 9 SDK to PATH for --desktop-peers")
    env = dict(os.environ, DOTNET_CLI_HOME=str(work), DOTNET_CLI_TELEMETRY_OPTOUT="1",
               DOTNET_NOLOGO="1", DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE="1")
    project = work / "desktop"
    project.mkdir()
    (project / "global.json").write_text(json.dumps({"sdk": {"version": "9.0.100", "rollForward": "latestFeature"}}))
    (project / "Relay.csproj").write_text("""<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net9.0</TargetFramework>
    <ImplicitUsings>enable</ImplicitUsings>
    <Nullable>enable</Nullable>
  </PropertyGroup>
</Project>""")
    shutil.copyfile(TESTS / "WindowsProgressRelay.cs", project / "Program.cs")
    shutil.copyfile(ROOT / "native/SeaReader.Native/CloudApiClient.cs", project / "CloudApiClient.cs")
    subprocess.run([dotnet, "build", "--disable-build-servers", "-p:NuGetAudit=false", "-o", str(work / "bin")],
                   cwd=project, env=env, check=True)
    subprocess.run(["xcrun", "swiftc", "-module-cache-path", str(work / "modules"),
                    str(ROOT / "native/macos/Sources/SeaReaderCloudClient.swift"), str(TESTS / "MacProgressRelay.swift"),
                    "-o", str(work / "mac")], cwd=work, check=True)
    return [[str(work / "mac")], [dotnet, str(work / "bin/Relay.dll")]]


def stop_peer(peer):
    if peer.poll() is None:
        peer.terminate()
        try:
            peer.wait(timeout=10)
        except subprocess.TimeoutExpired:
            peer.kill()
            peer.wait()


def clients(work, cert, apk, desktop):
    config = work / "apple.json"
    with apple.booted_simulator("SeaReader Bookmark Relay", apple.DEVICES["iphone"][1],
                                "com.apple.CoreSimulator.SimRuntime.iOS-18-1") as device:
        apple.sim("keychain", device, "add-root-cert", str(cert))
        android = [sys.executable, "-B", str(TESTS / "verify_android_multilingual.py"), "--device", "phone",
                   "--cloud-bookmark-relay", str(work / "android.json"), "--apk", str(apk)]
        ios = [str(ROOT / "native/ios/check.sh"), "-jobs", "4", "-destination", f"platform=iOS Simulator,id={device}",
               "-parallel-testing-enabled", "NO", "-only-testing:SeaReaderTests/MobileBookmarkRelayTests"]
        with ExitStack() as stack:
            log = stack.enter_context((work / "ios.log").open("w+"))
            peers = []
            for cmd in desktop:
                process = subprocess.Popen(cmd, cwd=work)
                stack.callback(stop_peer, process)
                peers.append(process)
            peer = subprocess.Popen(android, cwd=ROOT)
            stack.callback(stop_peer, peer)
            result = subprocess.run(ios, env=dict(os.environ, SEAREADER_RELAY_CONFIG=str(config)),
                                    stdout=log, stderr=subprocess.STDOUT, cwd=ROOT)
            log.seek(0)
            lines = [line.strip() for line in log if any(key in line for key in
                     ("error:", "APPLE_DESKTOP_", "APPLE_RELAY_", "APPLE_REVERSE_RELAY_", "Test Case ", "Executed ", "TEST FAILED", "TEST SUCCEEDED"))]
            for line in lines[-16:]:
                print(line, flush=True)
            result.check_returncode()
            for marker in ("APPLE_RELAY_PROGRESS_CONFLICT_PASS", "APPLE_RELAY_PASS", "APPLE_REVERSE_RELAY_PASS", "APPLE_RELAY_BIG5_PASS",
                           "APPLE_RELAY_VERTICAL_REPAIR_PASS", "APPLE_RELAY_VERTICAL_PASS", "APPLE_RELAY_PDF_PASS"):
                if not any(marker in line for line in lines):
                    raise RuntimeError(f"Missing iOS result {marker}")
            if desktop and not any("APPLE_DESKTOP_PROGRESS_PASS" in line for line in lines):
                raise RuntimeError("Missing desktop to iOS progress result")
            for process in peers:
                process.wait(timeout=30)
                if process.returncode:
                    raise RuntimeError("Desktop sync client failed")
            if peer.wait() != 0:
                raise RuntimeError("Android relay failed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--desktop-peers", action="store_true", help="Include Swift and .NET desktop API clients")
    args = parser.parse_args()
    apk = args.apk.resolve(strict=True)
    work = Path(os.environ["SEAREADER_SCRATCH"]) / "bookmark-relay"
    site = work / "website"
    site.mkdir(parents=True)
    desktop = build_desktop(work) if args.desktop_peers else []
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
            peers = {"apple": ios, "android": android}
            if desktop:
                digest = hashlib.sha256(("臺灣舊書館，海港與燈塔。繁體中文閱讀記錄。" * 5).encode("big5")).hexdigest()
                (work / "cert.der").write_bytes(ssl.PEM_cert_to_DER_cert(cert.read_text()))
                devices = {ios["deviceId"], android["deviceId"]}
                for name in ("mac", "windows"):
                    session = issue_session(origin, cert, name)
                    if session["accountId"] != ios["accountId"] or session["deviceId"] in devices:
                        raise RuntimeError("Expected four distinct devices on the same account")
                    devices.add(session["deviceId"])
                    peers[name] = session
                    session["bookId"] = "txt:" + digest
                ios["desktopBook"] = android["desktopBook"] = "txt:" + digest
            android["certificate"] = cert.read_text()
            refs = device_references([peer["deviceId"] for peer in peers.values()])
            for name, peer in peers.items():
                (work / (name + ".json")).write_text(json.dumps(dict(peer, references=refs)))
            clients(work, cert, apk, desktop)
            verify_revocation(cert, peers)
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
