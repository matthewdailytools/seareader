"""Run native multilingual reading tests on disposable Android emulators."""

import argparse
from contextlib import contextmanager
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import platform
import re
import shlex
import shutil
import socket
import sqlite3
import struct
import subprocess
import sys
import tempfile
from threading import Thread
import time
from typing import NamedTuple
from urllib.parse import quote
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[2]
APP = "com.matthewdailytools.seareader"
RUNNER = f"{APP}.test/{APP}.LibraryTestRunner"
PROFILES = {
    "phone": ("pixel_6", "android-35", "google_apis"),
    "tablet": ("pixel_tablet", "android-34", "default"),
    "tablet35": ("pixel_tablet", "android-35", "google_apis"),
    "api26": ("pixel_2", "android-26", "google_apis"),
    "phone16k": ("pixel_6", "android-35", "google_apis_ps16k"),
}


def system_image_package(profile):
    _, version, flavor = PROFILES[profile]
    abi = "arm64-v8a" if platform.machine() in ("arm64", "aarch64") else "x86_64"
    return f"system-images;{version};{flavor};{abi}"


def run(*command, **options):
    return subprocess.run(command, check=True, **options)


def prepare_project(work, *, direction_variants=False):
    android = work / "native/android"
    app = android / "app"
    app.mkdir(parents=True)
    original = ROOT / "native/android"
    for name in ("gradlew", "gradle.properties", "settings.gradle.kts"):
        shutil.copy2(original / name, android)
    shutil.copytree(original / "gradle", android / "gradle")
    shutil.copy2(original / "app/build.gradle.kts", app)
    shutil.copytree(original / "app/src", app / "src")
    (android.parent / "SeaReader.Native").symlink_to(ROOT / "native/SeaReader.Native", target_is_directory=True)
    samples = app / "src/androidTest/assets/multilingual"
    command = [sys.executable, "-B", str(ROOT / "native/tests/FormatFeed/multilingual_fixtures.py"), str(samples)]
    if direction_variants:
        command.extend(["--direction-variants", "--mixed-default-direction", "--mixed-vertical-first"])
    run(*command)
    return android, {file.name for file in samples.iterdir() if file.suffix in (".txt", ".epub")}


def payload(apk):
    with zipfile.ZipFile(apk) as archive:
        if archive.testzip() is not None:
            raise RuntimeError(f"Corrupted APK {apk}")
        return {entry.filename: hashlib.sha256(archive.read(entry)).digest()
                for entry in archive.infolist() if not entry.is_dir() and
                not (entry.filename.startswith("META-INF/") and
                     entry.filename.endswith((".RSA", ".DSA", ".EC", ".SF", "/MANIFEST.MF")))}


def sign_apks(work, sdk, candidate, runner, bundle, bundletool, *, previous_apk=None):
    key = work / "qa.jks"
    run("keytool", "-genkeypair", "-keystore", str(key), "-storepass", "android",
        "-keypass", "android", "-alias", "qa", "-keyalg", "RSA", "-keysize", "2048",
        "-validity", "2", "-dname", "CN=Disposable SeaReader QA",
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    signer = sdk / "build-tools/35.0.0/apksigner"
    signed = []
    packages = [(runner, "runner.apk")] if runner is not None else []
    if candidate is not None:
        packages.insert(0, (candidate, "candidate.apk"))
    if previous_apk is not None:
        if candidate is not None and payload(previous_apk) == payload(candidate):
            raise RuntimeError("Upgrade requires two different APK payloads")
        packages.append((previous_apk, "previous.apk"))
    for original, name in packages:
        target = work / name
        run(str(signer), "sign", "--ks", str(key), "--ks-pass", "pass:android",
            "--out", str(target), str(original))
        run(str(signer), "verify", str(target))
        if name != "runner.apk" and payload(original) != payload(target):
            raise RuntimeError(f"Signing changed the APK payload for {original.name}")
        if name == "candidate.apk":
            run(str(sdk / "build-tools/35.0.0/zipalign"), "-c", "-P", "16", "4", str(target))
            print("Verified the signed candidate APK retains 16 KB ZIP alignment.", flush=True)
        signed.append(target)

    if previous_apk is not None:
        print(f"Previous APK SHA-256 {hashlib.sha256(previous_apk.read_bytes()).hexdigest()}", flush=True)
    if candidate is not None:
        print(f"Release APK SHA-256 {hashlib.sha256(candidate.read_bytes()).hexdigest()}", flush=True)
        return signed, None

    archive = work / "candidate.apks"
    run(bundletool, "validate", f"--bundle={bundle}", stdout=subprocess.DEVNULL)
    run(bundletool, "build-apks", f"--bundle={bundle}", f"--output={archive}",
        f"--aapt2={sdk / 'build-tools/35.0.0/aapt2'}", f"--ks={key}", "--ks-pass=pass:android",
        "--ks-key-alias=qa", "--key-pass=pass:android")
    print(f"Release AAB SHA-256 {hashlib.sha256(bundle.read_bytes()).hexdigest()}", flush=True)
    return signed, archive


def prepare_split_apks(work, sdk, key, adb, bundletool, archive):
    spec = work / f"{key}-device.json"
    splits = work / f"{key}-splits"
    run(bundletool, "get-device-spec", f"--adb={adb[0]}", f"--device-id={adb[2]}", f"--output={spec}")
    run(bundletool, "extract-apks", f"--apks={archive}", f"--device-spec={spec}", f"--output-dir={splits}")
    apks = sorted(splits.rglob("*.apk"))
    if len(apks) < 2:
        raise RuntimeError(f"Expected multiple APK splits for {key}")
    build_tools = sdk / "build-tools/35.0.0"
    certificates = set()
    for apk in apks:
        run(str(build_tools / "zipalign"), "-c", "-P", "16", "4", str(apk))
        proof = subprocess.check_output(
            [str(build_tools / "apksigner"), "verify", "--min-sdk-version", "26", "--print-certs", str(apk)],
            text=True,
        )
        certificate, = re.findall(r"^Signer #1 certificate SHA-256 digest: ([0-9a-f]{64})$", proof, re.MULTILINE)
        certificates.add(certificate)
    if len(certificates) != 1:
        raise RuntimeError(f"APK splits do not share one signing certificate for {key}")
    print(f"Verified signatures and 16 KB ZIP alignment for {len(apks)} splits.", flush=True)
    return apks


def install_split_apks(key, adb, apks, *, replace=False):
    expected = {hashlib.sha256(apk.read_bytes()).hexdigest(): apk.name for apk in apks}
    if len(expected) != len(apks):
        raise RuntimeError(f"Duplicate APK content in split inputs for {key}")
    run(*adb, "install-multiple", *(["-r"] if replace else []), *map(str, apks))
    paths = subprocess.check_output([*adb, "shell", "pm", "path", APP], text=True).splitlines()
    actual = set()
    for row in paths:
        path = row.removeprefix("package:")
        digest = subprocess.check_output([*adb, "shell", "sha256sum", path], text=True).split()[0]
        if digest not in expected:
            raise RuntimeError(f"Installed APK bytes differ: {path}")
        actual.add(digest)
        print(f"INSTALLED_SPLIT {expected[digest]} {digest} installed={Path(path).name}", flush=True)
    if actual != set(expected) or len(paths) != len(apks):
        raise RuntimeError(f"Installed split set differs for {key}")


@contextmanager
def emulator_port():
    for port in range(5580, 5680, 2):
        # Hold a separate loopback socket until the emulator stops. The console
        # and adb sockets themselves must be released before the emulator starts.
        with socket.socket() as reservation:
            try:
                reservation.bind(("127.0.0.1", port + 10000))
                with socket.socket() as console, socket.socket() as adb:
                    console.bind(("127.0.0.1", port))
                    adb.bind(("127.0.0.1", port + 1))
            except OSError:
                continue
            yield port
            return
    raise RuntimeError("No emulator port pair is available")


def prepare_temporary_userdata(sdk, key, avd):
    # Emulator 33.1 expands new partitions to 6 GiB despite the 2G AVD
    # setting. Only initialize known layouts in a newly created temporary AVD.
    target = avd / "userdata-qemu.img"
    if target.exists() or target.is_symlink():
        return
    image = sdk.joinpath(*system_image_package(key).split(";"))
    template = image / "userdata.img"
    data = image / "data"
    if template.is_symlink() or data.is_symlink():
        return
    marker = data / "empty_data_disk"
    formatter = sdk / "emulator/bin64/mkfs.ext4"
    if template.exists() or marker.is_symlink() or not marker.is_file() or not os.access(formatter, os.X_OK):
        return
    with tempfile.TemporaryDirectory(dir=avd) as temp:
        disk = Path(temp) / "data.img"
        run(str(formatter), "-q", "-F", "-b", "4096", "-L", "data", str(disk), "524288")
        if disk.stat().st_size != 2 * 1024**3:
            raise RuntimeError("Unexpected temporary userdata size")
        os.link(disk, target)


def wait_for_boot(emulator, adb, name):
    # First boot of a fresh system image can exceed three minutes on a busy build host.
    # Still require the assigned AVD and sys.boot_completed before installing anything.
    deadline = time.monotonic() + 420
    while time.monotonic() < deadline and emulator.poll() is None:
        try:
            avd = subprocess.run([*adb, "emu", "avd", "name"], text=True, capture_output=True, timeout=5)
            if avd.returncode == 0 and avd.stdout.splitlines()[:1] == [name]:
                boot = subprocess.run([*adb, "shell", "getprop", "sys.boot_completed"], text=True,
                                      capture_output=True, timeout=5)
                if boot.returncode == 0 and boot.stdout.strip() == "1":
                    return
        except subprocess.TimeoutExpired:
            pass
        time.sleep(2)
    raise RuntimeError(f"Simulator {name} did not boot on its assigned port")


def instrument(adb, *options, while_running=None):
    command = [*adb, "shell", "am", "instrument", "-w", "-r", *options, RUNNER]
    if while_running is None:
        output = subprocess.check_output(command, text=True)
    else:
        with tempfile.TemporaryFile(mode="w+t") as log, subprocess.Popen(
            command, stdout=log, stderr=subprocess.STDOUT, text=True
        ) as process:
            try:
                while_running(process)
                process.wait(timeout=120)
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait()
                log.seek(0)
                output = log.read()
                print(output.rstrip(), flush=True)
        if process.returncode:
            raise RuntimeError(f"Android instrumentation exited with {process.returncode}")
    if while_running is None:
        print(output.rstrip(), flush=True)
    if not re.search(r"^INSTRUMENTATION_CODE: -1$", output, re.MULTILINE):
        raise RuntimeError("Android instrumentation failed")
    return output


def verify_translation_models(adb):
    ui = AndroidUI(adb)

    def translate(mode):
        ui.shell("am", "force-stop", APP)
        output = instrument(adb, "-e", "translation_only", "true", "-e", "translation_fixture", mode)
        if f"PASS: translation model mode: {mode}" not in output:
            raise RuntimeError(f"Translation model phase {mode} did not report success")

    for mode in ("uncached", "download", "japanese-download"):
        translate(mode)
    ui.shell("svc", "data", "disable")
    ui.shell("svc", "wifi", "disable")
    deadline = time.monotonic() + 30
    offline = r"(?m)^Active default network: none\s*$"
    while not re.search(offline, ui.shell("dumpsys", "connectivity", timeout=10)):
        if time.monotonic() >= deadline:
            raise RuntimeError("The isolated emulator still has an active default network")
        time.sleep(1)
    print("No active default network", flush=True)
    for mode in ("cached", "japanese-cached"):
        translate(mode)
        if not re.search(offline, ui.shell("dumpsys", "connectivity", timeout=10)):
            raise RuntimeError(f"Default network returned during translation phase {mode}")


def wait_for_default_transport(ui, transport):
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        status = ui.shell("dumpsys", "connectivity", timeout=10)
        default = re.search(r"Active default network: (\d+)", status)
        if default:
            agent = re.search(rf"NetworkAgentInfo\{{network\{{{default[1]}\}}[^\n]+", status)
            if agent and f"Transports: {transport} " in agent[0] and re.search(r"\bVALIDATED\b", agent[0]):
                print(f"Validated default network: {transport}", flush=True)
                return
        time.sleep(1)
    raise RuntimeError(f"The isolated emulator did not switch its default network to {transport}")


def instrument_wifi_policy(adb, options, fixture):
    ui = AndroidUI(adb)
    ui.shell("svc", "data", "enable")
    ui.shell("svc", "wifi", "disable")
    try:
        wait_for_default_transport(ui, "CELLULAR")

        def switch_to_wifi(process):
            deadline = time.monotonic() + 120
            while process.poll() is None and time.monotonic() < deadline:
                log = ui.shell("logcat", "-d", "-s", "SeaReaderTests:I", timeout=10)
                if "is queued; enable Wi-Fi" in log:
                    ui.shell("svc", "wifi", "enable")
                    wait_for_default_transport(ui, "WIFI")
                    return
                time.sleep(1)
            raise RuntimeError("The Wi-Fi-only jobs did not reach their cellular wait checkpoint")

        return instrument(adb, *options, "-e", "wifi_queue_fixture", fixture, while_running=switch_to_wifi)
    finally:
        ui.shell("svc", "wifi", "enable")


class AndroidUI:
    def __init__(self, adb):
        self.adb = adb

    def shell(self, *args, timeout=30):
        return subprocess.check_output([*self.adb, "shell", *args], text=True, timeout=timeout).strip()

    def stop_after_reading(self):
        # Polling can outlive an ANR dialog. Check each book before events roll
        # out of the buffer, including an input timeout during focus loss.
        check_reader_anr(self.adb)
        self.shell("am", "force-stop", APP)
        check_reader_anr(self.adb)

    @staticmethod
    def labels(node):
        return node.get("text", ""), node.get("content-desc", "")

    @staticmethod
    def bounds(node):
        return tuple(map(int, re.findall(r"\d+", node.get("bounds", ""))))

    def screen_pixels(self):
        screenshot = subprocess.check_output([*self.adb, "exec-out", "screencap"], timeout=20)
        width, height, pixel_format = struct.unpack_from("<III", screenshot)
        header = len(screenshot) - width * height * 4
        if pixel_format not in (1, 2) or header not in (12, 16):
            raise RuntimeError(f"Unexpected screencap format {pixel_format}, header {header}")
        return width, height, memoryview(screenshot)[header:]

    def wait_for(self, predicate):
        return self.wait_for_match(lambda nodes: next((node for node in reversed(nodes) if predicate(node)), None))

    def wait_for_match(self, match, *, timeout=45, include_labels=True):
        deadline = time.monotonic() + timeout
        nodes = []
        dump_timeouts = 0
        killed_dumps = 0
        transport_interruptions = 0
        while (remaining := deadline - time.monotonic()) > 0:
            try:
                dumped = self.shell("uiautomator", "dump", "/sdcard/seareader-qa.xml", timeout=min(12, remaining))
                remaining = deadline - time.monotonic()
                if "dumped to:" not in dumped or remaining <= 0:
                    continue
                xml = self.shell("cat", "/sdcard/seareader-qa.xml", timeout=min(12, remaining))
            except subprocess.TimeoutExpired:
                dump_timeouts += 1
                continue
            except subprocess.CalledProcessError as error:
                if error.returncode == 137:
                    killed_dumps += 1
                elif error.returncode == 255:
                    transport_interruptions += 1
                    time.sleep(0.25)
                else:
                    raise
                continue
            nodes = list(ET.fromstring(xml).iter("node"))
            found = match(nodes)
            # Leaf XML elements can be falsey. Only None and the boolean False mean retry.
            if found is not None and found is not False:
                return found
        details = ""
        if include_labels:
            texts = [label for node in nodes for label in self.labels(node) if label]
            details = f" Visible labels: {texts[:35]}"
        raise RuntimeError(f"Expected control or text was absent after {dump_timeouts} UI dump timeouts, "
                           f"{killed_dumps} killed dumps and {transport_interruptions} transport interruptions."
                           f"{details}")

    def tap(self, node):
        x1, y1, x2, y2 = self.bounds(node)
        self.shell("input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))

    def exact(self, *names):
        choices = {name.casefold() for name in names}
        return self.wait_for(lambda node: any(label.casefold() in choices for label in self.labels(node)))

    def button(self, *names):
        self.tap(self.exact(*names))

    def launch(self):
        self.shell("am", "start", "-W", "-a", "android.intent.action.MAIN", "-c",
                   "android.intent.category.LAUNCHER", "-n", f"{APP}/.MainActivity")

    def import_book(self, source):
        filename = source.name
        path = f"/sdcard/Download/{filename}"
        self.shell("mkdir", "-p", "/sdcard/Download")
        run(*self.adb, "push", str(source), path, stdout=subprocess.DEVNULL)
        # The system Downloads provider can lag behind files pushed directly over adb.
        self.shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
                   "-d", f"file:///storage/emulated/0/Download/{quote(filename, safe='')}")
        self.launch()
        self.open_import_picker()
        self.choose_file(filename)
        return path

    def open_import_picker(self):
        import_labels = ("Import", "导入", "Import Files", "导入文件")
        library_labels = ("Library", "书库")

        def next_control(nodes):
            for labels in (import_labels, library_labels):
                for node in reversed(nodes):
                    if node.get("package") == APP and any(label in labels for label in self.labels(node)):
                        return node
            return None

        for _ in range(4):
            control = self.wait_for_match(next_control)
            self.tap(control)
            if any(label in import_labels for label in self.labels(control)):
                break
        else:
            raise RuntimeError("Could not open the import action in the library")

    def choose_file(self, filename):
        def is_file(node):
            return node.get("package") != APP and any(
                label == filename or label.startswith(filename + ", ") for label in self.labels(node)
            )

        def file_item(nodes):
            row = next((node for node in reversed(nodes) if node.get("clickable") == "true" and
                        any(is_file(child) for child in node.iter("node"))), None)
            # Older DocumentsUI can expose the title without a clickable row.
            return row if row is not None else next((node for node in nodes if is_file(node)), None)

        item = self.wait_for(lambda node: is_file(node) or
                             any(label in ("Show roots", "Open navigation drawer") for label in self.labels(node)))
        if not is_file(item):
            self.tap(item)
            self.button("Downloads")
        # Select the whole file row, rather than tapping a nested title beside the preview control.
        self.tap(self.wait_for_match(file_item))

        # The picker can report the row before its window accepts the tap.
        # Refresh the tree before each retry and stop as soon as SeaReader returns.
        def after_tap(nodes):
            if any(node.get("package") == APP for node in nodes):
                return False, None
            row = file_item(nodes)
            if row is not None:
                return True, row

        for _ in range(3):
            retry, row = self.wait_for_match(after_tap)
            if not retry:
                return
            self.tap(row)
        self.wait_for(lambda node: node.get("package") == APP)

    def open_book(self, title, kind):
        book = self.wait_for(lambda node: node.get("package") == APP and any(
            label == title or (label.startswith(title) and kind in label) for label in self.labels(node)
        ))
        started = time.monotonic()
        self.tap(book)
        return started

    def go_to_page(self, progress, page):
        self.tap(progress)
        field = self.wait_for(lambda node: node.get("class") == "android.widget.EditText")
        self.tap(field)
        current = field.get("text", "")
        if current.isdecimal():
            self.shell("input", "keyevent", "KEYCODE_MOVE_END", *(["KEYCODE_DEL"] * len(current)))
        self.shell("input", "text", page)
        self.button("Go", "前往")


def reader_anr_main_thread(traces):
    """Keep only SeaReader's main thread, excluding unrelated processes and headers."""
    for process in re.split(r"^----- pid \d+ .*?$", traces, flags=re.MULTILINE):
        if not re.search(rf"^Cmd line: {re.escape(APP)}$", process, re.MULTILINE):
            continue
        main = re.search(r'^"main".*?(?=\n(?:\n|"|-----)|\Z)', process, re.MULTILINE | re.DOTALL)
        if main:
            return main[0]
    return None


def check_reader_anr(adb):
    events = subprocess.run([*adb, "logcat", "-b", "events", "-d", "-s", "am_anr:I"],
                            capture_output=True, text=True, check=True, timeout=15)
    for line in events.stdout.splitlines():
        if re.search(rf"\bam_anr\s*:\s*\[\d+,\d+,{re.escape(APP)},", line):
            raise RuntimeError(f"SeaReader stopped responding during the UI check: {line}")


def hosted_workos_form(nodes, browser):
    # Match the staging tenant in browser chrome, never a hostname in page content.
    host = "perceptive-pine-45-staging.authkit.app"
    labels = set()
    field = {
        "test.seareader.browser": "origin",
        "com.android.chrome": "url_bar",
        "org.chromium.webview_shell": "url_field",
    }.get(browser)
    if not field:
        return False
    addresses = []
    for node in nodes:
        if node.get("package") != browser:
            continue
        if node.get("resource-id") == browser + ":id/" + field:
            addresses.append(node.get("text", ""))
        else:
            labels.update(label.strip() for label in AndroidUI.labels(node))
    if len(addresses) != 1:
        return False
    url = addresses[0]
    address = (url == "https://" + host or url.startswith("https://" + host + "/")
               or (browser == "com.android.chrome" and (url == host or url.startswith(host + "/"))))
    return (address and not labels.isdisjoint({"Continue with email", "使用电子邮件继续", "使用電子郵件繼續"})
            and not labels.isdisjoint({"Sign up", "注册", "註冊"}))


def build_test_browser(work, sdk):
    source = ROOT / "native/tests/chooser"
    tools = sdk / "build-tools/35.0.0"
    platform = sdk / "platforms/android-35/android.jar"
    out = work / "chooser"
    out.mkdir()
    apk = out / "browser.apk"
    run(tools / "aapt", "package", "-M", source / "AndroidManifest.xml", "-S", source / "res",
        "-I", platform, "-J", out, "-F", apk)
    run("javac", "--release", "8", "-classpath", platform, "-d", out, source / "Browser.java", out / "R.java")
    run(tools / "d8", "--lib", platform, "--min-api", "34", "--output", out, *out.rglob("*.class"))
    with zipfile.ZipFile(apk, "a") as archive:
        archive.write(out / "classes.dex", "classes.dex", compress_type=zipfile.ZIP_DEFLATED)
    run(tools / "apksigner", "sign", "--ks", work / "qa.jks", "--ks-pass", "pass:android", apk)
    return apk


def alternate_browser_choice(nodes):
    choices = {node.get("text", "").split("\n")[-1]: node for node in nodes
               if node.get("package") == APP and "\n" in node.get("text", "")}
    if "com.android.chrome" in choices:
        return choices.get("test.seareader.browser")
    return None


def verify_hosted_workos_browser(adb, *, use_system_browser=False, alternate_browser_apk=None):
    ui = AndroidUI(adb)
    browser = "com.android.chrome"
    if use_system_browser:
        handler = ui.shell("cmd", "package", "resolve-activity", "--brief",
                           "-a", "android.intent.action.VIEW", "-d", "https://example.com")
        component = re.search(r"^([\w.]+)/[\w.]+$", handler, re.MULTILINE)
        if component is None:
            raise RuntimeError(f"The system image did not resolve an HTTPS browser: {handler}")
        browser = component[1]
    reopen = ("Reopen sign-in page", "重新打开登录网页")
    choose = ("Choose another browser", "选择其他浏览器")
    sign_in = ("Sign in or register with WorkOS", "通过 WorkOS 登录或注册")
    browser_error = ("The browser could not be opened.", "无法打开浏览器。")

    def hosted_form(choosing, browser):
        onboarding = {"Use without an account", "Continue without an account", "No thanks", "Not now", "Keep Google"}

        def browser_state(nodes):
            if choosing:
                target = "WebView Browser Tester" if use_system_browser else "Chrome"
                for node in nodes:
                    if (node.get("package") in {"android", "com.android.intentresolver"}
                            and node.get("text") == target):
                        return False, node
            if hosted_workos_form(nodes, browser):
                return True, None
            for node in nodes:
                if (node.get("resource-id", "").endswith(":id/permission_deny_button") or
                        (node.get("package") == browser and onboarding.intersection(ui.labels(node)))):
                    return False, node
            return None

        for _ in range(5):
            # Cold Chrome startup and the remote page can outlast a native UI transition.
            # Browser labels may contain the full authorization URL.
            ready, node = ui.wait_for_match(browser_state, timeout=100, include_labels=False)
            if ready:
                return
            ui.tap(node)
        raise RuntimeError(f"{browser} did not leave its first-run prompts")

    ui.launch()
    ui.button("Settings", "设置")
    ui.button("Cloud sync", "阅读云同步")
    ui.exact(*sign_in)
    scope = ("Sync book details, reading positions, and bookmarks for TXT, EPUB, and PDF. Upload or download originals individually.",
             "同步 TXT、EPUB 和 PDF 的书目信息、阅读进度与书签。原书可逐本上传或下载。")
    ui.exact(*scope)

    cancel = ("Cancel sign-in", "取消登录")
    sign_in_labels = {label.casefold() for label in sign_in}
    scope_labels = {label.casefold() for label in scope}
    stale = {label.casefold() for label in (*reopen, *choose, *cancel, *browser_error, "Sync now", "立即同步")}

    def signed_out(nodes):
        # Require a single coherent app snapshot. The scope itself contains “Sync”.
        panel = [node for node in nodes if node.get("package") == APP]
        labels = {label.casefold() for node in panel for label in ui.labels(node)}
        return (not labels.isdisjoint(scope_labels)
                and labels.isdisjoint(stale)
                and any(node.get("enabled") == "true" and
                        any(label.casefold() in sign_in_labels for label in ui.labels(node))
                        for node in panel))

    ui.shell("pm", "disable-user", "--user", "0", browser)
    try:
        ui.button(*sign_in)
        ui.exact(*browser_error)
        ui.exact(*reopen)
        print("HOSTED WORKOS BROWSER UNAVAILABLE: authorization remains available", flush=True)
    finally:
        ui.shell("pm", "enable", "--user", "0", browser)

    def recovered(nodes):
        labels = {label for node in nodes if node.get("package") == APP for label in ui.labels(node)}
        return bool(labels.intersection(reopen)) and not labels.intersection(browser_error)

    for attempt, action in enumerate((reopen, reopen, choose), start=1):
        alternate = action == choose and alternate_browser_apk is not None
        if alternate:
            run(*adb, "install", "-t", str(alternate_browser_apk), timeout=60)
            ui.button(*choose)
            ui.wait_for_match(alternate_browser_choice, include_labels=False)
            ui.shell("input", "keyevent", "KEYCODE_BACK")
            ui.wait_for_match(recovered, include_labels=False)
            print("Dismissed dual browser chooser with sign-in pending", flush=True)
        ui.button(*action)
        if alternate:
            ui.tap(ui.wait_for_match(alternate_browser_choice, include_labels=False))
            hosted_form(False, "test.seareader.browser")
            print("Verified hosted form in QA Browser", flush=True)
        else:
            hosted_form(action == choose, browser)
        print(f"HOSTED WORKOS BROWSER LOADED: attempt {attempt}", flush=True)
        if use_system_browser or alternate:
            ui.shell("input", "keyevent", "KEYCODE_BACK")
        else:
            ui.launch()
        ui.wait_for_match(recovered, include_labels=False)
    ui.button(*cancel)
    ui.wait_for_match(signed_out, include_labels=False)
    check_reader_anr(adb)
    print(f"HOSTED WORKOS BROWSER PASS: unavailable, opened in {browser}, reopened and cancelled", flush=True)


def verify_epub_system_exchange(adb, work, exchange_output=None):
    ui = AndroidUI(adb)
    try:
        run(*adb, "root", timeout=15, stderr=subprocess.PIPE, text=True)
    except subprocess.CalledProcessError as error:
        if "unable to connect for root: closed" not in error.stderr:
            raise RuntimeError(error.stderr.strip()) from error
        print("ADB closed the root request after install, reconnecting to the same emulator", flush=True)
        run(*adb, "wait-for-device", timeout=30)
        run(*adb, "root", timeout=15)
    run(*adb, "wait-for-device", timeout=30)
    if not ui.shell("id").startswith("uid=0"):
        raise RuntimeError("The isolated emulator must support reading the Release database")
    fixtures = ROOT / "native/tests/FormatFeed/epub-exchange"
    book = fixtures / "en.epub"
    digest = hashlib.sha256(book.read_bytes()).hexdigest()
    ui.import_book(book)

    def snapshot(phase):
        directory = work / f"exchange-{adb[-1]}-{phase}"
        directory.mkdir()
        app_data = f"/data/user/0/{APP}"
        database = "library.db"
        run(*adb, "pull", f"{app_data}/databases/{database}", str(directory / database),
            stdout=subprocess.DEVNULL)
        wal = f"{app_data}/databases/{database}-wal"
        if subprocess.run([*adb, "shell", "test", "-f", wal], timeout=10).returncode == 0:
            run(*adb, "pull", wal, str(directory / f"{database}-wal"), stdout=subprocess.DEVNULL)
        with sqlite3.connect(directory / database) as connection:
            position, = connection.execute("SELECT id, opened, page, source_offset FROM books")
            marks = connection.execute("SELECT book_id, page, source_offset FROM page_marks").fetchall()
        if position[0] != digest or ui.shell("sha256sum", f"{app_data}/files/books/{digest}").split()[0] != digest:
            raise RuntimeError("The imported EPUB differs from the original")
        return position, marks

    initial = snapshot("initial")
    if initial != ((digest, 0, 0, None), []):
        raise RuntimeError(f"The fixture must start without reading data: {initial}")
    valid = fixtures / "from-ios.json"
    generic = work / "reading-data-generic.bin"
    plain = work / "reading-data-plain.txt"
    shutil.copyfile(valid, generic)
    shutil.copyfile(valid, plain)
    invalid = work / "truncated-exchange.json"
    invalid.write_text('{"schema":"seareader.windows.reading-data","version":1,"books":[', encoding="utf-8")
    oversized = work / "oversized-exchange.json"
    with oversized.open("wb") as stream:
        stream.truncate(64 * 1024 * 1024 + 1)
    for source in (valid, invalid, oversized, generic, plain):
        run(*adb, "push", str(source), f"/sdcard/Download/{source.name}", stdout=subprocess.DEVNULL)

    def open_exchange_settings():
        ui.shell("am", "force-stop", APP)
        ui.launch()
        ui.button("Settings", "设置")
        ui.button("Reading Data Transfer", "阅读数据交换")
        ui.wait_for(lambda node: any(
            ("personal notes" in label and "custom bookmark names" in label)
            or ("私人笔记" in label and "书签名称" in label) for label in ui.labels(node)))

    def open_exchange_file(filename):
        open_exchange_settings()
        ui.button("Import Reading Data", "导入阅读数据")

        def is_document(node):
            return node.get("package") != APP and filename in ui.labels(node)

        item = ui.wait_for(lambda node: is_document(node) or
                           any(label in ("Show roots", "Open navigation drawer") for label in ui.labels(node)))
        if not is_document(item):
            ui.tap(item)
            ui.button("Downloads", "下载")

        def document_row(nodes):
            for node in reversed(nodes):
                if node.get("clickable") == "true" and any(is_document(child) for child in node.iter("node")):
                    return node
            return next((node for node in nodes if is_document(node)), None)

        def row_or_scrollable_list(nodes):
            row = document_row(nodes)
            if row is not None:
                return row, True
            for node in reversed(nodes):
                bounds = ui.bounds(node)
                if (node.get("package") in ("com.android.documentsui", "com.google.android.documentsui")
                        and node.get("scrollable") == "true" and bounds[3] - bounds[1] > 100):
                    return node, False
            return None

        for _ in range(6):
            target, is_row = ui.wait_for_match(row_or_scrollable_list)
            if is_row:
                ui.tap(target)
                return
            left, top, right, bottom = ui.bounds(target)
            x = (left + right) // 2
            height = bottom - top
            ui.shell("input", "swipe", str(x), str(top + height * 3 // 4),
                     str(x), str(top + height // 4), "350")
        raise RuntimeError(f"The system picker did not show {filename!r} after scrolling Downloads")

    def show_preview(source=valid):
        open_exchange_file(source.name)
        ui.exact("Matched books: 1 · Missing originals: 0 · Unmapped locations: 0 · Reading days: 0.",
                 "匹配 1 本，缺少原书 0 本，无法定位 0 条，文件含 0 天阅读统计。")

    def merge(source=valid, *, stop_after_confirmation=False):
        show_preview(source)
        ui.button("Merge on This Device", "合并到本机")
        ui.exact("Reading data merged.", "已合并阅读数据。")
        if not stop_after_confirmation:
            ui.button("OK", "好")
        ui.shell("am", "force-stop", APP)

    def reopen_at(marker):
        ui.launch()
        ui.button("Library", "书库")
        ui.open_book("Harbor Reading Log", "EPUB")
        ui.wait_for(lambda node: node.get("package") == APP and
                    any(marker in label for label in ui.labels(node)))

    show_preview(plain)
    ui.button("Cancel", "取消")
    if snapshot("cancel") != initial:
        raise RuntimeError("Cancel changed the reading position or bookmarks")
    print("PASS: Windows v1 JSON offered as plain text reached the merge preview", flush=True)
    merge()
    (_, opened, page, offset), marks = snapshot("merged")
    if opened <= 0 or page <= 0 or offset is None or marks != [(digest, page, offset)]:
        raise RuntimeError(f"Expected a matching EPUB reading position and bookmark: {page}, {offset}, {marks}")
    for source, english, chinese in (
        (invalid, "Choose a valid SeaReader reading data JSON file.", "请选择有效的 SeaReader 阅读数据 JSON 文件。"),
        (oversized, "The file is larger than 64 MiB.", "文件超过 64 MiB。"),
    ):
        open_exchange_file(source.name)
        ui.exact("Could Not Import Reading Data", "无法导入阅读数据")
        ui.exact(english, chinese)
        ui.button("OK", "好")
        ui.shell("am", "force-stop", APP)
        if snapshot(f"rejected-{source.stem}") != ((digest, opened, page, offset), marks):
            raise RuntimeError(f"Rejecting {source.name} changed the existing reading position or bookmarks")
        print(f"PASS: {source.name} rejected and existing reading data preserved", flush=True)
    reopen_at("English closing marker.")
    folio = ui.wait_for(lambda node: node.get("package") == APP and
                        re.match(r"^\d+(?:[–-]\d+)? / \d+(?:\n|$)", node.get("text", "")))
    ui.go_to_page(folio, "1")
    opening = "English opening marker."
    ui.wait_for(lambda node: node.get("package") == APP and any(opening in label for label in ui.labels(node)))
    ui.shell("am", "force-stop", APP)
    local_position, local_marks = snapshot("local-progress")
    if local_position[2] != 0 or local_position[1] <= 0 or local_marks != marks:
        raise RuntimeError("The reader did not save the new local position with the original bookmark")
    merge(generic)
    if snapshot("repeated") != (local_position, local_marks):
        raise RuntimeError("Reimporting the same EPUB data altered local progress or duplicated its bookmark")
    print("PASS: Windows v1 JSON offered as an opaque binary retained local reading data on repeat merge", flush=True)
    layout_key = "reader_epub_default_layout"
    preferences_path = f"/data/user/0/{APP}/shared_prefs/reading.xml"
    for imported_mode in ("scroll", "page"):
        source = work / f"reading-layout-{imported_mode}.json"
        data = json.loads(valid.read_text())
        data["preferences"]["epub-reading-mode"] = imported_mode
        source.write_text(json.dumps(data), encoding="utf-8")
        run(*adb, "push", str(source), f"/sdcard/Download/{source.name}", stdout=subprocess.DEVNULL)
        merge(source, stop_after_confirmation=True)
        saved = ET.fromstring(ui.shell("cat", preferences_path)).find(f"string[@name='{layout_key}']")
        if saved is None or saved.text != "CONTINUOUS":
            raise RuntimeError(f"Continuous EPUB preference was lost after merging {imported_mode}")
        if snapshot(f"layout-{imported_mode}") != (local_position, local_marks):
            raise RuntimeError(f"Importing the {imported_mode} preference changed the local reading data")

    open_exchange_settings()
    ui.button("Export Reading Data", "导出阅读数据")
    ui.button("Show roots", "Open navigation drawer", "显示根目录", "打开导航抽屉")
    ui.button("Downloads", "下载")
    ui.button("Save", "保存")
    ui.exact("Export complete.", "已导出。")
    export_bytes = subprocess.check_output([*adb, "exec-out", "cat", "/sdcard/Download/SeaReader-reading-data.json"],
                                           timeout=30)
    exported = json.loads(export_bytes)
    if (exported["schema"], exported["version"], exported["preferences"].get("epub-reading-mode")) != (
        "seareader.windows.reading-data", 1, "scroll"
    ):
        raise RuntimeError("System export did not retain the Windows v1 EPUB layout")
    exported_book, = exported["books"]
    bookmark, = exported["bookmarks"]
    position, = exported["nativeEpubPositions"]
    if not all(key == digest for key in (exported_book["id"], bookmark["bookId"], position["bookId"])):
        raise RuntimeError("Exported EPUB data does not match the original book")
    prefix = "native-epub:"
    if not bookmark["position"].startswith(prefix) or not position["position"].startswith(prefix):
        raise RuntimeError("System export did not retain native EPUB anchors")
    bookmark_anchor = json.loads(bookmark["position"].removeprefix(prefix))
    local_anchor = json.loads(position["position"].removeprefix(prefix))
    if bookmark_anchor["chapter"] != 1 or local_anchor["chapter"] != 0:
        raise RuntimeError("System export did not retain the bookmark and local reading chapters")
    ui.shell("am", "force-stop", APP)
    print("PASS: system export retained Windows v1 EPUB layout, local position and bookmark", flush=True)
    reopen_at(opening)
    def find_layout_or_tools(nodes):
        for labels, is_layout in ((("Layout", "排版"), True), (("Reading Tools", "阅读工具"), False)):
            for node in reversed(nodes):
                if any(label.startswith(labels) for label in ui.labels(node)):
                    return node, is_layout
        return None

    control, layout_visible = ui.wait_for_match(find_layout_or_tools)
    if not layout_visible:
        ui.tap(control)
    ui.button("Layout", "排版")
    ui.button("Reading Layout", "阅读布局")
    selected_layout = ui.exact("Continuous Scroll", "连续滚动")
    if selected_layout.get("checked") != "true":
        raise RuntimeError("The reopened EPUB did not select the imported continuous layout")
    print(f"PASS: iOS EPUB exchange cancel, merge, malformed-file rejection, repeat merge and cold reopen, "
          f"page {page}, offset {offset}", flush=True)
    print("PASS: Android retained the imported continuous EPUB default through immediate force-stop and a conflicting import",
          flush=True)
    # Reopening the reader updates the last-opened time. Compare the entire row across the preview itself.
    ui.shell("am", "force-stop", APP)
    before_conflict = snapshot("before-conflict")
    position_before, marks_before = before_conflict
    if position_before[2:] != local_position[2:] or marks_before != local_marks:
        raise RuntimeError(f"Reopening changed local progress or bookmarks: {before_conflict}")

    # Exercise equivalent wire positions in the real picker after validating the clean export.
    def note_preview(filename, first, second):
        package = json.loads(valid.read_text())
        anchor = package["bookmarks"][0]["position"]
        package["annotations"] = [
            dict(id=index, bookId=digest, position=raw, quotation="", note=text, updatedAt=index, highlight="none")
            for index, (raw, text) in enumerate(((anchor, first), (anchor.replace("{", "{ ", 1), second)), 1)
        ]
        source = work / filename
        source.write_text(json.dumps(package), encoding="utf-8")
        run(*adb, "push", str(source), f"/sdcard/Download/{source.name}", stdout=subprocess.DEVNULL)
        open_exchange_file(filename)
        ui.exact("Matched books: 1 · Missing originals: 0 · Unmapped locations: 0 · Reading days: 0.\n\n"
                 "The file contains different notes at the same location. Only the first at each location is used. "
                 "Notes skipped: 1. Existing local notes are kept.",
                 "匹配 1 本，缺少原书 0 本，无法定位 0 条，文件含 0 天阅读统计。\n\n"
                 "文件中同一位置有不同的页笔记。仅导入每处的第一条，跳过 1 条。已有本机笔记不会被覆盖。")

    def verify_note(phase, expected):
        ui.shell("am", "force-stop", APP)
        if snapshot(phase) != before_conflict:
            raise RuntimeError(f"{phase} changed local progress or bookmark location")
        with sqlite3.connect(work / f"exchange-{adb[-1]}-{phase}" / "library.db") as connection:
            stored = connection.execute("SELECT note, bookmarked FROM page_marks").fetchall()
        if stored != [(expected, 1)]:
            raise RuntimeError(f"{phase} did not preserve the expected page note and bookmark: {stored}")

    note_preview("conflicting-notes.json", "First harbor note", "Other harbor note")
    ui.button("Cancel", "取消")
    verify_note("cancel-conflict", "")
    for index, first in enumerate(("First harbor note", "Later note")):
        note_preview(f"note-merge-{index}.json", first, "Other harbor note")
        ui.button("Merge on This Device", "合并到本机")
        ui.exact("Reading data merged.", "已合并阅读数据。")
        verify_note(f"merge-conflict-{index}", "First harbor note")
    print("PASS: native conflict count, cancellation, first note and local override protection", flush=True)
    if exchange_output is not None:
        with exchange_output.open("xb") as output:
            output.write(export_bytes)
        print(f"Android system export SHA-256 {hashlib.sha256(export_bytes).hexdigest()}", flush=True)


def open_downloads_for_batch(ui):
    # Recents can also contain the UI dump. A drawer entry is not proof that
    # Downloads is the active directory, even if the expected books are visible.
    def location(nodes):
        picker = [node for node in nodes if "documentsui" in node.get("package", "")]
        downloads = [node for node in picker if "Downloads" in ui.labels(node)]
        if any(node.get("resource-id", "").endswith("/breadcrumb_text") for node in downloads):
            return "ready", None
        if (any(not node.get("resource-id") and node.get("class") == "android.widget.TextView"
                for node in downloads) and not any("Recent files" in ui.labels(node) for node in picker)):
            return "ready", None
        if downloads:
            return "folder", downloads[0]
        for node in picker:
            if any(label in ("Show roots", "Open navigation drawer") for label in ui.labels(node)):
                return "drawer", node
        return None

    # The first tap during the picker's launch animation can be lost. Only
    # repeat an action after a fresh snapshot still shows its original control.
    for _ in range(5):
        action, node = ui.wait_for_match(location)
        if action == "ready":
            return
        ui.tap(node)
    raise RuntimeError("DocumentsUI did not enter Downloads before batch selection")


def select_downloads_batch(ui, names):
    open_downloads_for_batch(ui)
    layout = ui.exact("List view", "Grid view")
    if "List view" in ui.labels(layout):
        ui.tap(layout)
        ui.exact("Grid view")
    first = ui.wait_for_match(lambda nodes: next((node for node in nodes if any(
        label.partition(", ")[0] in names for label in ui.labels(node))), None))
    x1, y1, x2, y2 = ui.bounds(first)
    x, y = str((x1 + x2) // 2), str((y1 + y2) // 2)
    ui.shell("input", "swipe", x, y, x, y, "800")
    ui.exact("1 selected")
    select = ui.exact("More options", "Select all")
    ui.tap(select)
    if "More options" in ui.labels(select):
        ui.button("Select all")
    ui.exact(f"{len(names)} selected")


class Big5Leaf(NamedTuple):
    folio: str
    bounds: tuple[int, int, int, int]
    start: int
    end: int

    @property
    def total(self):
        return int(self.folio.split(" / ")[1])


def big5_snapshot(nodes, source, *, ending):
    """Match the visible text and progress from one DocumentsUI return or reader frame."""
    marker = "繁體中文舊編碼終點。" if ending else "繁體中文舊編碼起點。"
    app_nodes = [node for node in nodes if node.get("package") == APP]
    progress = [(node, match) for node in app_nodes
                if (match := re.fullmatch(r"(?:(\d+)[–-])?(\d+) / (\d+)", node.get("text", "").partition("\n")[0]))]
    if len(progress) != 1:
        return None
    control, match = progress[0]
    first, last, total = int(match[1] or match[2]), int(match[2]), int(match[3])
    if not (1 <= first <= last <= total and last - first <= 1):
        return None
    if (ending and last != total) or (not ending and first != 1):
        return None
    for node in app_nodes:
        bounds = AndroidUI.bounds(node)
        if len(bounds) != 4 or bounds[0] >= bounds[2] or bounds[1] >= bounds[3]:
            continue
        for text in AndroidUI.labels(node):
            if marker not in text or len(text) <= len(marker):
                continue
            start = len(source) - len(text) if ending else 0
            if source.startswith(text, start):
                return control, Big5Leaf(match[0], bounds, start, start + len(text))
    return None


def verify_mixed_files_import(adb, work, *, share=False, resize_phone=False):
    from FormatFeed.multilingual_fixtures import write_device_archive

    archive = work / "mixed-device-samples.zip"
    if not archive.exists():
        write_device_archive(archive, mixed_share=True)
    ui = AndroidUI(adb)
    files = {}
    with zipfile.ZipFile(archive) as samples:
        for member in samples.namelist():
            if member.startswith("mixed-share/"):
                path = work / Path(member).name
                path.write_bytes(samples.read(member))
                files[path.name] = path
                run(*adb, "push", str(path), f"/sdcard/Download/{path.name}", stdout=subprocess.DEVNULL)
                ui.shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
                         "-d", f"file:///storage/emulated/0/Download/{path.name}")

    source = files["zh-hant-big5.txt"].read_text(encoding="big5").rstrip("\r\n")

    def big5_folio(phase, *, ending=True, ready=lambda leaf: True):
        def frame(nodes):
            result = big5_snapshot(nodes, source, ending=ending)
            return result if result and ready(result[1]) else None

        result = ui.wait_for_match(frame)
        print(f"Big5 {phase}: {result[1]}", flush=True)
        return result

    def open_big5(marker):
        def control(nodes):
            app_nodes = [node for node in nodes if node.get("package") == APP]
            if any(marker in label for node in app_nodes for label in ui.labels(node)):
                return "reading", None
            for labels, action in ((("zh-hant-big5", "renamed-big5"), "book"),
                                   (("Back", "返回"), "back"), (("Library", "书库"), "library")):
                for node in reversed(app_nodes):
                    if any(label.startswith(labels) for label in ui.labels(node)):
                        return action, node
            return None

        for _ in range(5):
            action, node = ui.wait_for_match(control)
            if action == "reading":
                return
            ui.tap(node)
            if action == "book":
                return
        raise RuntimeError("Could not open the shared Big5 original")

    def expect_filtered_shelf():
        ui.exact("No matching books", "没有匹配的书籍")
        ui.exact("Format · TXT", "格式 · TXT")

    def expect_missing_attachment(action, *extras):
        ui.shell("am", "start", "-W", "-a", f"android.intent.action.{action}", "-t", "text/plain",
                 "-n", f"{APP}/.MainActivity", *extras)
        ui.exact("No file received", "没有收到文件")
        ui.exact("Share a book as a file or choose one on this device.",
                 "请从其他应用分享书籍文件，或在本机选择文件。")

    if share:
        expect_missing_attachment("SEND", "--es", "android.intent.extra.TEXT", "OnlyTextNotABook")
        ui.button("Cancel", "取消")
        ui.exact("Library", "书库")
        expect_missing_attachment("SEND", "--eu", "android.intent.extra.STREAM", "file:///sdcard/Download/Rejected.txt")
        ui.button("Cancel", "取消")
        ui.shell("am", "start", "-W", "-a", "android.intent.action.SEND", "-t", "text/plain",
                 "-n", f"{APP}/.MainActivity", "--eu", "android.intent.extra.STREAM",
                 "content://example.invalid/not-readable/Expired.txt")
        ui.exact("Expired.txt: This file is unavailable. Select or share it again.",
                 "Expired.txt: 无法访问此文件，请重新选择或分享。")
        ui.button("OK", "好")
        ui.exact("No books yet", "暂无书籍")
        ui.shell("am", "force-stop", APP)
        print("Text-only share cancelled and unavailable attachment showed only its filename and guidance", flush=True)
    else:
        ui.launch()
    saved_folio = None
    summaries = []
    for attempt in range(2):
        if attempt:
            # The second batch arrives while the Library search hides every book.
            ui.button("Format · All Formats", "格式 · 全部格式")
            ui.button("TXT")
            ui.button("Search", "搜索")
            ui.tap(ui.wait_for(lambda node: node.get("class") == "android.widget.EditText"))
            ui.shell("input", "text", "AbsentHarbor")
            ui.button("Search", "搜索")
            expect_filtered_shelf()
        if share:
            component = ui.shell("cmd", "package", "resolve-activity", "--brief",
                                 "-a", "android.intent.action.OPEN_DOCUMENT",
                                 "-c", "android.intent.category.OPENABLE", "-t", "'*/*'").splitlines()[-1]
            documents = component.partition("/")[0]
            if documents not in ("com.android.documentsui", "com.google.android.documentsui"):
                raise RuntimeError(f"Unexpected system file manager: {component}")
            ui.shell("am", "force-stop", documents)
            ui.shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "-n",
                     f"{documents}/com.android.documentsui.files.FilesActivity",
                     "-d", "content://com.android.providers.downloads.documents/root/downloads")
        else:
            if attempt:
                ui.open_import_picker()
                ui.wait_for(lambda node: "documentsui" in node.get("package", ""))
                ui.shell("input", "keyevent", "KEYCODE_BACK")
                expect_filtered_shelf()
                ui.open_import_picker()
                ui.choose_file("truncated.epub")
                ui.wait_for(lambda node: node.get("package") == APP and any(
                    "truncated.epub" in label for label in ui.labels(node)))
                ui.button("OK", "好")
                expect_filtered_shelf()
                print("Cancellation and failed import retained the search and TXT filter", flush=True)
            ui.open_import_picker()
        select_downloads_batch(ui, files)
        if share:
            ui.button("Share", "分享")
            for _ in range(3):
                node = ui.wait_for(lambda item: any(label in ("Sharing 5 files", "Share via", "Share")
                                                     for label in ui.labels(item)))
                if "Share" not in ui.labels(node):
                    header = node
                    break
                ui.tap(node)
            else:
                header = ui.exact("Sharing 5 files")
            if "Sharing 5 files" in ui.labels(header):
                x1, y1, x2, y2 = ui.bounds(header)
                x = str((x1 + x2) // 2)
                ui.shell("input", "swipe", x, str((y1 + y2) // 2), x, "180", "400")
            ui.button("SeaReader")
        else:
            ui.button("Select", "Open", "选择", "打开")
        error = ui.wait_for(lambda node: node.get("package") == APP and any(
            "truncated.epub" in label for label in ui.labels(node)))
        summaries.append(error.get("text", ""))
        if any(message in summaries[-1] for message in ("This file is unavailable.", "无法访问此文件")):
            raise RuntimeError("A damaged EPUB was incorrectly reported as an inaccessible attachment")
        ui.button("OK", "好")
        print("Mixed file batch displayed the damaged EPUB error", flush=True)
        if attempt:
            ui.exact("Format · All Formats", "格式 · 全部格式")
            for titles in (("zh-hant-big5", "renamed-big5"), ("港の縦書き日誌",), ("يوميات الميناء",)):
                ui.wait_for(lambda node: node.get("package") == APP and any(
                    title in label for title in titles for label in ui.labels(node)))
            print("Mixed import revealed Big5, Japanese and Arabic books despite previous filters", flush=True)
        if share and attempt == 0:
            open_big5("繁體中文舊編碼起點。")
            progress, opening = big5_folio("opening", ending=False)
            ui.go_to_page(progress, str(opening.total))
            _, saved_folio = big5_folio("saved")
            if saved_folio.folio == opening.folio or saved_folio.total != opening.total:
                raise RuntimeError("Shared Big5 original did not advance to its last page")
            ui.shell("input", "keyevent", "KEYCODE_BACK")
    if share:
        ui.shell("am", "force-stop", APP)
        ui.launch()
        open_big5("繁體中文舊編碼終點。")
        _, reopened = big5_folio("reopened")
        if reopened != saved_folio:
            raise RuntimeError(f"Repeated system sharing changed the saved folio: {saved_folio} → {reopened}")
        print(f"Repeated system sharing retained Big5 folio {reopened} after a cold launch", flush=True)
        expect_missing_attachment("SEND_MULTIPLE")
        ui.button("Import Files", "导入文件")
        ui.wait_for(lambda node: "documentsui" in node.get("package", ""))
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        _, returned = big5_folio("picker cancelled")
        if returned != saved_folio:
            raise RuntimeError(f"Cancelling the share fallback moved the reader: {saved_folio} → {returned}")
        print(f"Empty batch opened DocumentsUI and returned to Big5 folio {returned}", flush=True)
        if resize_phone:
            width, height = map(int, re.findall(r"(\d+)x(\d+)", ui.shell("wm", "size"))[-1])
            print(f"Big5 viewport {width}x{height}, {ui.shell('wm', 'density')}, "
                  f"font scale {ui.shell('settings', 'get', 'system', 'font_scale')}, "
                  f"navigation {ui.shell('settings', 'get', 'secure', 'navigation_mode')}", flush=True)
            try:
                ui.shell("wm", "size", f"{width}x{height + height // 10}")
                big5_folio("taller window", ready=lambda leaf: (
                    leaf.bounds[3] > returned.bounds[3] and leaf.total < returned.total
                    and leaf.start < returned.start and leaf.end == returned.end))
            finally:
                ui.shell("wm", "size", "reset")
            big5_folio("restored window", ready=lambda leaf: leaf == returned)

    if not all(message.startswith(("3 books are in your library.", "3 本书已在书库中。")) for message in summaries):
        raise RuntimeError(f"Expected three unique books in both partial success reports: {summaries}")
    checksums = sorted({hashlib.sha256(path.read_bytes()).hexdigest()
                        for name, path in files.items() if name != "truncated.epub"})
    if len(checksums) != 3:
        raise RuntimeError("Mixed import expected three distinct valid book originals")
    instrument(adb, "-e", "multilingual_reader_mode", "mixed-files-share" if share else "mixed-files-import",
               "-e", "mixed_import_sha256", ",".join(checksums))


def verify_import_visibility(adb, work):
    from FormatFeed.multilingual_fixtures import write_base_fixtures

    directory = work / "import-visibility"
    write_base_fixtures(directory)
    books = {path.name: path for path in directory.iterdir() if path.suffix in (".txt", ".epub")}
    target = books.pop("en.epub")
    ui = AndroidUI(adb)
    for name, path in books.items():
        run(*adb, "push", str(path), f"/sdcard/Download/{name}", stdout=subprocess.DEVNULL)
        ui.shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
                 "-d", f"file:///storage/emulated/0/Download/{name}")
    ui.launch()
    ui.open_import_picker()
    select_downloads_batch(ui, books)
    ui.button("Select", "Open", "选择", "打开")
    ui.button("View", "显示")
    ui.button("Sort · Recently Read", "排序 · 最近阅读")
    ui.button("Manual Order", "手工排序")
    ui.button("View", "显示")
    ui.button("Switch to List", "切换到列表")

    def cards(nodes):
        return [node for node in nodes if node.get("package") == APP and node.get("clickable") == "true"
                and any(kind in node.get("content-desc", "") for kind in ("TXT", "EPUB"))]

    visible = ui.wait_for_match(lambda nodes: cards(nodes) or None)
    if len(visible) >= len(books):
        raise RuntimeError("The shelf needs to extend beyond the visible list")
    ui.button("Format · All Formats", "格式 · 全部格式")
    ui.button("TXT")
    ui.exact("Format · TXT", "格式 · TXT")
    # adb push preserves mtime. Publish the final fixture above the previous batch
    # in the system picker's most-recent-first list.
    target.touch()
    ui.import_book(target)

    def imported_row(nodes):
        return next((row for row in cards(nodes) if row.get("content-desc").startswith("Harbor Reading Log")
                     and "EPUB" in row.get("content-desc")), None)

    row = ui.wait_for_match(imported_row)
    ui.tap(row)
    ui.wait_for(lambda node: any("English opening marker." in label for label in ui.labels(node)))
    ui.shell("input", "keyevent", "KEYCODE_BACK")
    restored = ui.wait_for_match(imported_row)
    if ui.bounds(restored) != ui.bounds(row):
        raise RuntimeError(f"Reading moved the imported row: {ui.bounds(row)} → {ui.bounds(restored)}")
    ui.button("View", "显示")
    ui.exact("Sort · Manual Order", "排序 · 手工排序")
    print(f"Imported English EPUB after {len(books)} books ({len(visible)} visible), "
          f"opened and returned to row {ui.bounds(restored)} in manual order", flush=True)
    checksums = [hashlib.sha256(book.read_bytes()).hexdigest() for book in (*books.values(), target)]
    instrument(adb, "-e", "multilingual_reader_mode", "import-visibility",
               "-e", "mixed_import_sha256", ",".join(checksums))


def verify_image_ocr_files(adb, work):
    from FormatFeed.fixtures import comic_page, rgb_png

    ui = AndroidUI(adb)
    samples = (
        ("QA-OCR-text.png", comic_page(1, "LANTERN ON", (45, 108, 106)), None),
        ("QA-OCR-blank.png", rgb_png(400, 220, b"\xff" * (400 * 220 * 3)),
         ("No text was recognized in this image.", "图片中未识别到文字。")),
        ("QA-OCR-broken.png", b"\x89PNG", ("Could not recognize text. Try again.", "识别失败，请重试。")),
    )
    for name, payload, _ in samples:
        path = work / name
        path.write_bytes(payload)
        run(*adb, "push", str(path), f"/sdcard/Download/{name}", stdout=subprocess.DEVNULL)

    def field(node):
        return node.get("package") == APP and node.get("class") == "android.widget.EditText"

    ui.launch()
    ui.button("Settings", "设置")
    for name, _, error in samples:
        ui.button("Image Text Recognition", "图片文字识别")
        ui.button("English and Latin Script", "英语及拉丁字母")
        ui.choose_file(name)
        if error is None:
            ui.exact("Recognition complete.", "识别完成。")
            editor = ui.wait_for(field)
            recognized = editor.get("text", "")
            if "HARBOR" not in recognized.upper():
                raise RuntimeError(f"Expected the comic fixture text, got {recognized!r}")
            ui.button("Copy", "复制")
        else:
            ui.exact(*error)
            if ui.exact("Copy", "复制").get("enabled") != "false":
                raise RuntimeError(f"Copy was enabled for {name}")
            print(f"PASS: {name} showed its error and disabled copy", flush=True)
        ui.button("Close", "关闭")
    output = instrument(adb, "-e", "expected_ocr_clipboard",
                        base64.b64encode(recognized.encode("utf-8")).decode("ascii"))
    if "foreground clipboard readback matched the recognized image text" not in output:
        raise RuntimeError("Did not read back the clipboard populated by the OCR Copy button")


def verify_catalog_download_actions(adb):
    from threading import Event
    held = {name: Event() for name in ("ledger", "cancel", "leave")}
    requests = []

    class CatalogHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            requests.append(self.path)
            name = self.path[1:].split(".")[0]
            if self.path.startswith("/release-") and self.path != "/release-recover":
                held[self.path[len("/release-"):]].set()
                body, mime = b"OK", "text/plain"
            elif self.path == "/catalog":
                body = (b'<feed xmlns="http://www.w3.org/2005/Atom"><title>Harbor Catalog</title>'
                        b'<entry><title>Harbor Annex</title><link type="application/atom+xml" title="Enter Annex" '
                        b'href="/annex"/></entry></feed>')
                mime = "application/atom+xml"
            elif self.path == "/annex":
                entries = "".join(f"<entry><title>Dock {i}</title></entry>" for i in range(24))
                for book in ("ledger", "recover", "cancel", "leave"):
                    entries += (f'<entry><title>Harbor {book}</title><link rel="http://opds-spec.org/acquisition" '
                                f'title="Get {book}" type="text/plain" href="/{book}.txt"/></entry>')
                entries += ('<entry><title>RSS</title><link type="application/atom+xml" '
                            'title="Read RSS" href="/rss"/></entry>')
                body = f'<feed xmlns="http://www.w3.org/2005/Atom"><title>Harbor Annex</title>{entries}</feed>'.encode()
                mime = "application/atom+xml"
            elif self.path == "/rss":
                body = (b'<rss version="2.0"><channel><title>Harbor RSS</title><item><title>Harbor direct</title>'
                        b'<enclosure url="/direct.txt" type="text/plain"/></item></channel></rss>')
                mime = "application/rss+xml"
            elif self.path == "/same":
                body, mime = b"<html><body>Harbor Web</body></html>", "application/octet-stream"
            elif name in ("ledger", "recover", "cancel", "leave", "direct") and self.path.endswith(".txt"):
                if name == "recover" and "/release-recover" not in requests:
                    self.send_error(404)
                    return
                if name in held and not held[name].wait(90):
                    self.send_error(504)
                    return
                body, mime = f"Harbor {name} by the blue lantern.\n".encode(), "text/plain"
            elif self.path == "/release-recover":
                body, mime = b"OK", "text/plain"
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                if name != "cancel":
                    raise

    with ThreadingHTTPServer(("127.0.0.1", 0), CatalogHandler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        port = f"tcp:{server.server_port}"
        try:
            run(*adb, "reverse", port, port)
            address = f"http://127.0.0.1:{server.server_port}/catalog"
            for phase in ("preview", "resume"):
                output = instrument(adb, "-e", "multilingual_reader_mode", "catalog-download-" + phase,
                                    "-e", "catalog_refresh_fixture", address)
                if f"PASS: catalog download {phase}" not in output:
                    raise RuntimeError(f"Incomplete catalog download check: {phase}")
                run(*adb, "shell", "am", "force-stop", APP)
            if requests.count("/catalog") != 2 or requests.count("/annex") != 3 or "/rss" not in requests:
                raise RuntimeError(f"Catalog navigation did not resume: {requests}")
            print(f"Catalog download HTTP requests: {requests}", flush=True)
        finally:
            for event in held.values():
                event.set()
            subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
            server.shutdown()
            thread.join()


def verify_catalog_return_focus(adb):
    requests = []

    class CatalogHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/catalog":
                title = "Focus Catalog Parent"
                entries = "".join(
                    f'<entry><title>{"Shared Volume" if number in (5, 17) else f"Focus Volume {number:02}"}</title>'
                    f'<link href="/child/{number}" title="Browse" type="application/atom+xml"/></entry>'
                    for number in range(32)
                )
                entries += '<link rel="next" href="/next" type="application/atom+xml"/>'
            elif self.path in ("/child/17", "/next"):
                title = "Focus Catalog Next" if self.path == "/next" else "Focus Child 17"
                entries = ""
            else:
                self.send_error(404)
                return
            requests.append(self.path)
            data = f'<feed xmlns="http://www.w3.org/2005/Atom"><title>{title}</title>{entries}</feed>'.encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/atom+xml")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    with ThreadingHTTPServer(("127.0.0.1", 0), CatalogHandler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        port = f"tcp:{server.server_port}"
        try:
            run(*adb, "reverse", port, port)
            address = f"http://127.0.0.1:{server.server_port}/catalog"
            output = instrument(adb, "-e", "multilingual_reader_mode", "catalog-return-focus",
                                "-e", "catalog_refresh_fixture", address)
            if requests != ["/catalog", "/child/17", "/child/17", "/next"] or "PASS: OPDS native input focus" not in output:
                raise RuntimeError(f"The native OPDS focus test did not visit the expected pages: {requests}")
        finally:
            try:
                subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
            finally:
                server.shutdown()
                thread.join()


def verify_catalog_offline(adb):
    # Neither an HTTP error nor a broken feed may replace the last readable subscription.
    responses = ["Original", 503, "broken", "Updated", 503]
    requests = []

    class CatalogHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            index = len(requests)
            requests.append(self.path)
            if self.path != "/catalog" or index >= len(responses):
                self.send_error(404)
                return
            version = responses[index]
            if version == 503:
                self.send_error(503)
                return
            volume = "One" if version == "Original" else "Two"
            data = b"Not a catalog" if version == "broken" else (
                f'<feed xmlns="http://www.w3.org/2005/Atom"><title>Harbor Offline {version}</title>'
                f'<entry><title>Harbor Volume {volume}</title>'
                '<link title="Browse" type="application/atom+xml" href="/child"/></entry></feed>'
            ).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/atom+xml")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    with ThreadingHTTPServer(("127.0.0.1", 0), CatalogHandler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        port = f"tcp:{server.server_port}"
        try:
            run(*adb, "reverse", port, port)
            address = f"http://127.0.0.1:{server.server_port}/catalog"
            for phase, count in (("seed", 1), ("reopen", len(responses))):
                if phase == "reopen":
                    run(*adb, "shell", "am", "force-stop", APP)
                output = instrument(adb, "-e", "multilingual_reader_mode", f"catalog-offline-{phase}",
                                    "-e", "catalog_refresh_fixture", address)
                if requests != ["/catalog"] * count or f"PASS: OPDS offline {phase}" not in output:
                    raise RuntimeError(f"Unexpected offline catalog {phase} result: {requests}")
        finally:
            try:
                subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
            finally:
                server.shutdown()
                thread.join()


def verify_catalog_refresh_position(adb):
    requests = []

    class CatalogHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path != "/catalog":
                self.send_error(404)
                return
            changed = bool(requests)
            requests.append(self.path)
            numbers = range(9, 45) if not changed else range(45)
            entries = "".join(
                '<entry><title>Harbor Volume</title>'
                f'<link rel="http://opds-spec.org/acquisition" href="/books/{number}.epub" '
                f'title="Download Volume {number:02}" type="application/epub+zip"/></entry>'
                for number in numbers
            )
            title = "Harbor Catalog Updated" if changed else "Harbor Catalog Original"
            data = f'<feed xmlns="http://www.w3.org/2005/Atom"><title>{title}</title>{entries}</feed>'.encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/atom+xml")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    with ThreadingHTTPServer(("127.0.0.1", 0), CatalogHandler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        port = f"tcp:{server.server_port}"
        try:
            run(*adb, "reverse", port, port)
            address = f"http://127.0.0.1:{server.server_port}/catalog"
            output = instrument(adb, "-e", "multilingual_reader_mode", "catalog-refresh-position",
                                "-e", "catalog_refresh_fixture", address)
            if requests != ["/catalog", "/catalog"] or "PASS: OPDS refresh inserted nine" not in output:
                raise RuntimeError(f"The native OPDS refresh did not complete against two responses: {requests}")
        finally:
            try:
                subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
            finally:
                server.shutdown()
                thread.join()


def verify_catalog_downloads(adb, work, assets):
    cases = (
        ("big5", "/big5", "港灣舊刊", "multilingual/zh-hant-big5.txt", "歸帆舊刊.txt", "下載歸帆", "繁體中文舊編碼起點。", "TXT",
         '<rss version="2.0"><channel><title>港灣舊刊</title><item><title>歸帆舊刊</title>'
         '<enclosure title="下載歸帆" url="/big5" type="text/plain"/></item></channel></rss>'),
        ("legacy", "/legacy", "Café Legacy Catalog", "harbor-legacy.mobi", "Legacy Fixture.mobi", "Download Legacy", "Café — AAA", "MOBI",
         '<rss version="2.0"><channel><title>Café Legacy Catalog</title><item><title>Legacy Fixture</title>'
         '<enclosure title="Download Legacy" url="/legacy" type="application/x-mobipocket-ebook"/>'
         '</item></channel></rss>'),
        ("kf8", "/kf8", "KF8 Catalog", "harbor-reflow.azw3", "kf8.azw3", "Download KF8", "Réadable KF8 fragment 1", "AZW3",
         '<feed xmlns="http://www.w3.org/2005/Atom"><title>KF8 Catalog</title><entry><title>KF8 Fixture</title>'
         '<link rel="http://opds-spec.org/acquisition" href="/kf8" title="Download KF8" '
         'type="application/vnd.amazon.ebook"/></entry></feed>'),
        ("huffman", "/download.html?edition=legacy", "Hüffman Catalog", "harbor-huff.mobi",
         "Huffman Fixture.mobi", "Download Huffman", "Harbor Harbor", "MOBI",
         '<?xml version="1.0" encoding="UTF-8"?>'
         '<rss version="2.0"><channel><title>Hüffman Catalog</title><item><title>Huffman Fixture</title>'
         '<enclosure title="Download Huffman" url="/download.html?edition=legacy" '
         'type="application/x-mobipocket-ebook"/></item></channel></rss>'),
    )
    routes = {}
    for stem, path, _, filename, _, _, _, _, feed in cases:
        if stem == "big5":
            response = (r'application/rss+xml; title="Archive; charset=UTF-8"; Charset="Big\5"', feed.encode("big5"))
        elif stem == "legacy":
            response = ("application/rss+xml; charset=Big5", feed.encode("utf-8-sig"))
        elif stem == "huffman":
            response = ("application/rss+xml; charset=unknown-charset", feed.encode())
        else:
            response = ("application/xml", feed.encode())
        routes[f"/{stem}-feed"] = response
        routes[path] = ("application/octet-stream", (assets / filename).read_bytes())

    class CatalogHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            response = routes.get(self.path)
            if response is None:
                self.send_error(404)
                return
            content_type, data = response
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    ui = AndroidUI(adb)
    run(*adb, "root", timeout=15)
    run(*adb, "wait-for-device", timeout=30)
    if not ui.shell("id").startswith("uid=0"):
        raise RuntimeError("The isolated emulator must support verifying imported Release books")
    app_data = f"/data/user/0/{APP}"
    with ThreadingHTTPServer(("127.0.0.1", 0), CatalogHandler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        port = f"tcp:{server.server_port}"
        try:
            run(*adb, "reverse", port, port)
            for stem, path, catalog, filename, job, action, marker, kind, _ in cases:
                digest = hashlib.sha256((assets / filename).read_bytes()).hexdigest()
                ui.launch()
                ui.button("Sources", "书源")
                ui.button("Subscriptions", "订阅")
                ui.button("Add", "添加")
                ui.tap(ui.wait_for(lambda node: node.get("class") == "android.widget.EditText"))
                ui.shell("input", "text", f"http://127.0.0.1:{server.server_port}/{stem}-feed")
                ui.button("Add", "添加")
                ui.exact(action)
                ui.shell("input", "keyevent", "KEYCODE_BACK")
                ui.exact("Subscriptions", "订阅")
                ui.button(catalog)
                ui.button(action)
                ui.exact("Added to the download queue.", "已加入下载队列。")
                ui.button("OK", "好", "确定")
                ui.button("Back", "返回")
                ui.button("Downloads", "下载")
                ui.exact(f"{job} · Downloaded", f"{job} · 已下载")
                ui.button("Preview", "预览")
                ui.wait_for(lambda node: any(marker in label for label in ui.labels(node)))
                ui.button("Add to Library", "加入书库")
                ui.button("Sources", "书源")
                ui.button("Downloads", "下载")
                ui.exact(f"{job} · In Library", f"{job} · 已入库")
                ui.button("Remove", "移除", "删除")
                ui.exact("No downloads", "暂无下载")
                ui.shell("am", "force-stop", APP)
                if ui.shell("sha256sum", f"{app_data}/files/books/{digest}").split()[0] != digest:
                    raise RuntimeError(f"The private library copy differs from the HTTP payload for {job}")
                db = work / f"catalog-{adb[-1]}-{stem}.db"
                remote = f"{app_data}/databases/library.db"
                run(*adb, "pull", remote, str(db), stdout=subprocess.DEVNULL)
                if subprocess.run([*adb, "shell", "test", "-f", remote + "-wal"], timeout=10).returncode == 0:
                    run(*adb, "pull", remote + "-wal", str(db) + "-wal", stdout=subprocess.DEVNULL)
                with sqlite3.connect(db) as connection:
                    title, detected = connection.execute("SELECT title, format FROM books WHERE id = ?",
                                                         (digest,)).fetchone()
                if detected.upper() != kind:
                    raise RuntimeError(f"Expected {kind}, got {detected} for {job}")
                ui.launch()
                ui.button("Library", "书库")
                ui.open_book(title, kind)
                ui.wait_for(lambda node: any(marker in label for label in ui.labels(node)))
                ui.shell("am", "force-stop", APP)
                print(f"PASS: {kind} {path} catalog system Back, HTTP download, preview, import and cold reopen "
                      f"after queue removal; SHA-256 {digest}", flush=True)
        except RuntimeError:
            traces = ui.shell("ls", "-t", "/data/anr").splitlines()
            if traces:
                trace = ui.shell("cat", f"/data/anr/{traces[0]}")
                for process in trace.split("----- pid ")[1:]:
                    if f"Cmd line: {APP}\n" in process:
                        main = re.search(r'^"main".*?(?=\n\n|\Z)', process, re.MULTILINE | re.DOTALL)
                        if main:
                            print(main[0], file=sys.stderr)
                        break
            raise
        finally:
            try:
                subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
            finally:
                server.shutdown()
                thread.join()


def verify_fixed_epub_preview_translation(adb, fixture):
    book = io.BytesIO()
    with zipfile.ZipFile(fixture) as original, zipfile.ZipFile(book, "w") as amended:
        for entry in original.infolist():
            data = original.read(entry)
            if entry.filename == "EPUB/chapter-2.xhtml":
                data = data.replace(b"</body>", b'<script>document.querySelector(".fixed-square").style.background="white";'
                                    b"</script></body>")
            amended.writestr(entry, data)
    payload = book.getvalue()

    class PreviewHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path != "/fixed.epub":
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/epub+zip")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    with ThreadingHTTPServer(("127.0.0.1", 0), PreviewHandler) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        port = f"tcp:{server.server_port}"
        try:
            run(*adb, "reverse", port, port)
            output = instrument(adb, "-e", "multilingual_reader_mode", "fixed-epub-preview-translation",
                                "-e", "fixed_preview_translation_fixture", f"http://127.0.0.1:{server.server_port}/fixed.epub")
            if "PASS: fixed EPUB download preview translated only the selected word" not in output:
                raise RuntimeError("Fixed EPUB download preview selection did not reach the native translation dialog")
        finally:
            try:
                subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
            finally:
                server.shutdown()
                thread.join()


def verify_large_txt_import(adb, work, *, single_line=False):
    ui = AndroidUI(adb)
    source = work / ("large-txt-single-line.txt" if single_line else "large-txt-harbor.txt")
    line = "Harbor lanterns guide the ferry. 潮來潮往，港灣的燈照著岸邊。"
    unit = (line + (" " if single_line else "\n")).encode()
    ending = "終" if single_line else "Harbor final marker."
    with source.open("wb") as book:
        if not single_line:
            book.write(b"Chapter 1: Harbor entrance\n")
        book.write(unit * (14 * 1024 * 1024 // len(unit)))
        if not single_line:
            book.write(b"\nChapter 2: Harbor departure\n")
        book.write(ending.encode())
        if not single_line:
            book.write(b"\n")

    def contains_text(node, marker):
        return node.get("package") == APP and marker in node.get("text", "")

    def reader_text(marker):
        return ui.wait_for(lambda node: contains_text(node, marker))

    def folio(node):
        if node.get("package") != APP:
            return None
        found = re.match(r"^(\d+)(?:[–-](\d+))? / (\d+)(?:\n|$)", node.get("text", ""))
        if found:
            first, last, total = found.groups()
            return int(first), int(last or first), int(total)
        return None

    def folio_node(match_page):
        return ui.wait_for(lambda node: (pages := folio(node)) and match_page(*pages))

    def show_folio(match_page):
        return folio_node(match_page).get("text").splitlines()[0]

    def jump_to_last_page():
        if single_line:
            progress = folio_node(lambda first, last, total: first == 1 and total > 1000)
            ui.go_to_page(progress, progress.get("text").splitlines()[0].split(" / ")[1])
        else:
            chapter = "Chapter 2: Harbor departure"

            def chapter_or_contents(nodes):
                for labels in ((chapter,), ("Contents", "目录"), ("Reading Tools", "阅读工具")):
                    control = next((node for node in nodes if any(label in labels for label in ui.labels(node))), None)
                    if control is not None:
                        return control, labels[0]
                return None

            control, label = ui.wait_for_match(chapter_or_contents)
            ui.tap(control)
            if label != chapter:
                if label == "Reading Tools":
                    ui.button("Contents", "目录")
                ui.button(chapter)
        reader_text(ending)
        return show_folio(lambda first, last, total: last == total and total > 1000)

    imported = ui.import_book(source)
    started = ui.open_book(source.stem, "TXT")
    opening = "潮來潮往，港灣的燈照著岸邊。"
    painted = None
    complete = None

    def observe_opening(nodes):
        nonlocal painted, complete
        observed = time.monotonic()
        if complete is None:
            for node in nodes:
                if (pages := folio(node)) and pages[0] == 1 and pages[2] > 1000:
                    complete = (observed, node.get("text").splitlines()[0])
                    break
        if painted is None:
            body = next((node for node in nodes if contains_text(node, opening)), None)
            if body is not None:
                width, height, pixels = ui.screen_pixels()
                left, top, right, bottom = ui.bounds(body)
                ink = (bytes.fromhex("262f28"), bytes.fromhex("f3eadb"))
                offsets = ((y * width + x) * 4
                           for y in range(max(0, top), min(height, bottom), 3)
                           for x in range(max(0, left), min(width, right), 3))
                count = sum(pixels[offset:offset + 3] in ink for offset in offsets)
                if count < 64:
                    raise RuntimeError(f"{source.name}: visible body node had only {count} rendered ink samples")
                painted = (time.monotonic(), count)
        return (painted, complete) if painted is not None and complete is not None else None

    (first_paint, ink_count), (stable, first) = ui.wait_for_match(observe_opening)
    print(f"LARGE TXT UI TIMING {source.name} painted-body={round((first_paint - started) * 1000)} ms "
          f"stable-folio={round((stable - started) * 1000)} ms ink-samples={ink_count}", flush=True)
    progress = folio_node(lambda first, last, total: first == 1 and total > 1000)
    total = folio(progress)[2]
    ui.tap(progress)
    left, top, right, bottom = ui.bounds(ui.exact("Quick Page Jump", "快速跳页"))
    ui.shell("input", "tap", str((left + right) // 2), str((top + bottom) // 2))
    draft = ui.wait_for(lambda node: node.get("class") == "android.widget.EditText"
                        and node.get("text", "").isdecimal() and 1 < int(node.get("text")) < total)
    ui.button("Cancel", "取消")
    if show_folio(lambda first, last, pages: first == 1 and pages == total) != first:
        raise RuntimeError(f"{source.name}: cancelling the page scrubber changed the opening folio")
    reader_text(opening)
    print(f"LARGE TXT SCRUBBER PASS {source.name} draft={draft.get('text')} total={total}; cancel kept page 1",
          flush=True)
    last = jump_to_last_page()
    ui.button("Return to Previous Location", "返回原位")
    reader_text(opening)
    restored = show_folio(lambda first, last, total: first == 1 and total > 1000)
    if restored != first or last.split(" / ")[1] != first.split(" / ")[1]:
        raise RuntimeError(f"Large TXT folios changed: {first} → {last} → {restored}")
    if jump_to_last_page() != last:
        raise RuntimeError("Large TXT navigation did not return to the same last page")
    pid = ui.shell("pidof", APP)
    ui.shell("rm", imported)
    ui.shell("am", "force-stop", APP)
    stopped = subprocess.run([*adb, "shell", "pidof", APP], capture_output=True, text=True, timeout=10)
    if not pid or stopped.returncode != 1 or stopped.stdout.strip():
        raise RuntimeError("Could not verify the original reader process was stopped")
    ui.launch()
    ui.button("Library", "书库")
    ui.open_book(source.stem, "TXT")
    reader_text(ending)
    reopened = show_folio(lambda first, last, total: last == total and total > 1000)
    new_pid = ui.shell("pidof", APP)
    if reopened != last or not new_pid or new_pid == pid:
        raise RuntimeError(f"Large TXT cold reopen changed process {pid} → {new_pid} or folio {last} → {reopened}")
    ui.shell("am", "force-stop", APP)
    print(f"LARGE TXT IMPORT PASS {source.name} {source.stat().st_size} bytes {first} → {last} → {restored}; "
          f"cold reopen {reopened}", flush=True)


def verify_system_split(adb, assets, *, large_text=False):
    ui = AndroidUI(adb)
    if large_text:
        ui.shell("settings", "put", "system", "font_scale", "2.0")
        if float(ui.shell("settings", "get", "system", "font_scale")) != 2.0:
            raise RuntimeError("The split-screen emulator did not retain 200% system text size")
    samples = {sample["name"]: sample for sample in json.loads((assets / "manifest.json").read_text())}
    settings = "com.android.settings"
    # This scenario drags a vertical divider between side-by-side app windows.
    physical_size = re.search(r"Physical size: (\d+)x(\d+)", ui.shell("wm", "size"))
    if physical_size is None:
        raise RuntimeError("Could not determine the tablet display size")
    display_width, display_height = map(int, physical_size.groups())
    ui.shell("wm", "user-rotation", "lock", "0" if display_width > display_height else "1")

    def frame(package):
        windows = ui.shell("dumpsys", "window", "windows")
        for window in re.split(r"(?=^ +Window #)", windows, flags=re.MULTILINE):
            if f"{package}/" not in window.partition("\n")[0] or "isVisible=true" not in window:
                continue
            match = re.search(r"\b(?:mFrame|frame)=\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]", window)
            if match:
                return tuple(map(int, match.groups()))
        return None

    def wait_for_frame(package, predicate, *, timeout=25):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            bounds = frame(package)
            if bounds and predicate(bounds):
                return bounds
            time.sleep(0.3)
        raise RuntimeError(f"{package} window did not reach the expected bounds. Last frame: {frame(package)}")

    def body(marker):
        return ui.wait_for(lambda node: node.get("package") == APP and marker in node.get("text", ""))

    def visible_chapter_paragraphs():
        def collect(nodes):
            text = "\n".join(node.get("text", "") for node in nodes if node.get("package") == APP)
            paragraphs = set(re.findall(r"\[2-\d{2}\]", text))
            return paragraphs if paragraphs and "Original 23" in text else None

        return ui.wait_for_match(collect)

    def open_contents():
        def toolbar_action(nodes):
            buttons = [node for node in nodes if node.get("package") == APP and node.get("clickable") == "true"]
            for labels, prefix in ((("Contents", "目录"), False), (("Reading Tools", "阅读工具"), True)):
                for node in buttons:
                    if any(label.startswith(labels) if prefix else label in labels for label in ui.labels(node)):
                        return node, prefix
            return None

        node, opens_toolbar = ui.wait_for_match(toolbar_action)
        ui.tap(node)
        if opens_toolbar:
            ui.button("Contents", "目录")

    def focus_leaf(bounds, fraction):
        left, top, right, bottom = bounds
        ui.shell("input", "tap", str(left + int((right - left) * fraction)), str((top + bottom) // 2))

    def choose_settings(full):
        settings_labels = ("Settings", "设置")
        chooser_labels = ("Tap another app to use split screen", "Choose another app to use split screen",
                          "Exit split screen selection")

        def selection(nodes):
            for node in reversed(nodes):
                if any(label in settings_labels for label in ui.labels(node)):
                    bounds = ui.bounds(node)
                    if len(bounds) == 4 and bounds[2] > bounds[0] and bounds[3] > bounds[1]:
                        return (node, None)
            prompt = next((label for node in nodes for label in ui.labels(node) if label in chooser_labels), None)
            return (None, prompt) if prompt else None

        tile, prompt = ui.wait_for_match(selection)
        if tile is not None:
            ui.tap(tile)
            return
        # The isolated tablet starts with Settings as its only other recent task.
        # Its card can be visible while Launcher omits it from the accessibility tree.
        left, top, right, bottom = full
        x = left + (right - left) * 69 // 100
        y = top + (bottom - top) * 24 // 100
        print(f"SYSTEM SPLIT CHOOSER {prompt!r}; selecting Settings card at {x},{y}", flush=True)
        ui.shell("input", "tap", str(x), str(y))

    def divider_touch_point():
        for window in ui.shell("dumpsys", "input").splitlines():
            if "SplitDivider" not in window:
                continue
            region = re.search(r"touchableRegion=\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]", window)
            if region:
                left, top, right, bottom = map(int, region.groups())
                if left < right and top < bottom:
                    return (left + right) // 2, (top + bottom) // 2
        return None

    for name, extension in (("zh-hant-big5", "txt"), ("ja-vertical", "epub"),
                            ("ar-rtl", "txt"), ("ar-rtl", "epub")):
        sample = samples[name]
        filename = f"{name}.{extension}"
        ui.shell("am", "force-stop", APP)
        ui.shell("am", "start", "-W", "-a", "android.settings.SETTINGS")
        imported = ui.import_book(assets / filename)
        ui.open_book(name if extension == "txt" else sample["title"], extension.upper())
        body(sample["first"])
        open_contents()
        ui.tap(ui.wait_for(lambda node: any(label.strip() == sample["headings"][1] for label in ui.labels(node))))
        ui.button("Close Contents", "关闭目录")
        full = wait_for_frame(APP, lambda bounds: bounds[2] - bounds[0] >= 2000)
        width = full[2] - full[0]
        if name == "ja-vertical":
            # With two WebViews, a UI dump may expose either leaf. Record its actual
            # paragraph markers alongside the original page label.
            wide_paragraphs = visible_chapter_paragraphs()
        else:
            body(sample["second"])

        open_contents()
        ui.exact("Close Contents", "关闭目录")
        ui.shell("input", "keyevent", "KEYCODE_APP_SWITCH")
        ui.button("Split", "Split screen", "分屏")
        choose_settings(full)

        def is_narrow(bounds):
            return 0 < bounds[2] - bounds[0] < width - 100

        def full_width(bounds):
            return bounds[2] - bounds[0] == width

        # Wait for both tasks: the first resized frame during the Launcher transition can
        # still use the opposite side of the display.
        wait_for_frame(settings, is_narrow)
        for _ in range(6):
            narrow = wait_for_frame(APP, is_narrow)
            windows = ui.shell("dumpsys", "window")
            if re.search(rf"mCurrentFocus=.*{re.escape(APP)}/", windows):
                break
            focus_leaf(narrow, 0.5)
            time.sleep(0.4)
        else:
            raise RuntimeError("The reader did not receive focus in system split screen")

        body(sample["second"])
        open_contents()
        ui.exact(sample["headings"][1])
        ui.button("Close", "关闭")
        body(sample["second"])
        # Allow the system divider to receive movement even while the guest redraws both apps.
        for attempt, duration in enumerate((1800, 2400, 3200)):
            active_reader = wait_for_frame(APP, lambda bounds: is_narrow(bounds) or full_width(bounds))
            if full_width(active_reader):
                restored = active_reader
                break
            beside = wait_for_frame(settings, is_narrow)
            if active_reader[0] < beside[0]:
                divider = (active_reader[2] + beside[0]) // 2
                destination = full[2] - 2
            else:
                divider = (beside[2] + active_reader[0]) // 2
                destination = full[0] + 2
            touch = divider_touch_point()
            if touch is not None:
                divider, middle = touch
            else:
                middle = (active_reader[1] + active_reader[3]) // 2
            print(f"SYSTEM SPLIT DIVIDER {divider},{middle} → {destination},{middle} ({duration} ms)", flush=True)
            ui.shell("input", "swipe", str(divider), str(middle), str(destination), str(middle), str(duration))
            try:
                restored = wait_for_frame(APP, full_width, timeout=8)
                break
            except RuntimeError:
                if attempt == 2:
                    raise
                print("SYSTEM SPLIT RETRY: divider moved or remained in split view", flush=True)
        ui.button("Close Contents", "关闭目录")
        if name == "ja-vertical":
            returned_paragraphs = visible_chapter_paragraphs()
            if not wide_paragraphs.intersection(returned_paragraphs):
                raise RuntimeError(f"Wide EPUB lost its original visible paragraphs: {wide_paragraphs} → {returned_paragraphs}")
        else:
            body(sample["second"])
        ui.shell("rm", imported)
        print(f"SYSTEM SPLIT PASS {filename} width={width}/{narrow[2] - narrow[0]}/{restored[2] - restored[0]} "
              f"anchor={sample['second']}", flush=True)


def verify_shelf_favorite_viewport(adb, assets):
    ui = AndroidUI(adb)
    for name in ("zh-hans", "en", "ko", "zh-hant-big5", "ja-vertical", "ar-rtl"):
        for extension in ("txt", "epub"):
            ui.shell("rm", ui.import_book(assets / f"{name}.{extension}"))
    ui.button("View", "显示")
    ui.button("Switch to List", "切换到列表")

    def visible_rows(nodes):
        for shelf in nodes:
            if shelf.get("package") != APP or shelf.get("class") != "android.widget.ListView":
                continue
            rows = []
            for card in shelf.iter("node"):
                description = card.get("content-desc", "")
                if card.get("clickable") != "true" or not re.search(r"[,，]\s*(?:TXT|EPUB)(?:[,，]|$)", description):
                    continue
                action = next((child for child in card.iter("node") if child.get("clickable") == "true"
                               and (child.get("content-desc", "").startswith("Book actions for ")
                                    or child.get("content-desc", "").endswith(" 的书籍操作"))), None)
                rows.append((description, ui.bounds(card), action))
            if rows:
                return ui.bounds(shelf), sorted(rows, key=lambda row: row[1][1])

    (left, top, right, bottom), first_rows = ui.wait_for_match(visible_rows)
    x = str((left + right) // 2)
    height = bottom - top
    ui.shell("input", "swipe", x, str(top + height * 5 // 6), x, str(top + height // 6), "650")
    viewport, scrolled = ui.wait_for_match(visible_rows)
    if first_rows[0][0] in [description for description, _, _ in scrolled]:
        raise RuntimeError(f"Library did not scroll past its first book: {first_rows[0][0]}")

    def row_positions(rows):
        return [(description, bounds[1], bounds[3]) for description, bounds, _ in rows]

    expected = row_positions(scrolled)
    target_index = next((index for index, (_, bounds, action) in enumerate(scrolled)
                         if viewport[1] < bounds[1] and bounds[3] < viewport[3] and action is not None), None)
    if target_index is None:
        raise RuntimeError(f"No complete book action row was visible in the scrolled library: {expected}")
    target = scrolled[target_index][0]
    for english, chinese in (("Add to Favorites", "加入收藏"), ("Remove from Favorites", "移出收藏")):
        action = scrolled[target_index][2]
        if action is None:
            raise RuntimeError(f"Book actions disappeared for {target}")
        ui.tap(action)
        ui.button(english, chinese)
        _, scrolled = ui.wait_for_match(visible_rows)
        actual = row_positions(scrolled)
        if actual != expected:
            raise RuntimeError(f"{english} moved the scrolled library while acting on {target}: "
                               f"expected {expected}, got {actual}")
    action = scrolled[target_index][2]
    if action is None:
        raise RuntimeError(f"Book actions disappeared for {target}")
    ui.tap(action)
    ui.exact("Add to Favorites", "加入收藏")
    ui.shell("input", "keyevent", "KEYCODE_BACK")
    print(f"SHELF FAVORITE VIEWPORT PASS {target} at y={expected[target_index][1]} after adding and removing", flush=True)


def verify_home_shortcuts(adb, assets, *, tablet):
    ui = AndroidUI(adb)
    sample = "HomeHarbor.txt"
    path = f"/sdcard/Download/{sample}"
    ui.shell("mkdir", "-p", "/sdcard/Download")
    run(*adb, "push", str(assets / "en.txt"), path, stdout=subprocess.DEVNULL)
    try:
        ui.shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
                 "-d", f"file:///storage/emulated/0/Download/{sample}")
        ui.launch()
        ui.exact("Settings", "设置")
        ui.button("Import", "导入")
        ui.wait_for(lambda node: "documentsui" in node.get("package", ""))
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        ui.exact("Settings", "设置")
        # A previous Library search must not hide a new import from Home.
        ui.button("Search Library", "搜索书库")
        ui.tap(ui.wait_for(lambda node: node.get("class") == "android.widget.EditText"))
        ui.shell("input", "text", "NoSuchTitle")
        ui.exact("NoSuchTitle")
        ui.button("Search", "搜索")
        ui.exact("View", "显示")
        ui.button("Home", "首页")
        ui.button("Import", "导入")
        ui.choose_file(sample)
        ui.wait_for(lambda node: node.get("package") == APP and
                    any("HomeHarbor" in label and "TXT" in label for label in ui.labels(node)))
        ui.exact("View", "显示")

        def find_shortcut():
            ui.shell("input", "keycombination", "KEYCODE_CTRL_LEFT", "KEYCODE_F")

        def focused_query(expected=None):
            ui.wait_for(lambda node: node.get("package") == APP and
                        node.get("class") == "android.widget.EditText" and node.get("focused") == "true" and
                        (expected is None or node.get("text") == expected))

        ui.button("Home", "首页")
        ui.exact("Settings", "设置")
        find_shortcut()
        focused_query()
        ui.shell("input", "text", "NoSuchTitle")
        focused_query("NoSuchTitle")
        find_shortcut()
        focused_query("NoSuchTitle")
        ui.button("Cancel", "取消")
        ui.exact("Settings", "设置")
        find_shortcut()
        focused_query()
        ui.shell("input", "text", "Harbor")
        focused_query("Harbor")
        ui.shell("input", "keyevent", "KEYCODE_ENTER")
        ui.exact("View", "显示")
        find_shortcut()
        focused_query("Harbor")
        ui.button("Cancel", "取消")
        ui.open_book("HomeHarbor", "TXT")
        def reader_visible():
            ui.wait_for(lambda node: any(label.startswith(("Reading Tools", "阅读工具"))
                                         for label in ui.labels(node)))

        reader_visible()
        find_shortcut()
        ui.exact("Find in Book", "书内查找")
        ui.button("Cancel", "取消")
        reader_visible()
        print("HOME CTRL+F PASS focus repeat cancel reopen Enter shelf query reader find", flush=True)

        for language, scale in (("en", "1.0"), ("zh-Hans", "2.0"), ("ja", "2.0"), ("en", "2.0")):
            ui.shell("am", "force-stop", APP)
            if not tablet and language == "zh-Hans":
                density = int(re.findall(r"density:\s*(\d+)", ui.shell("wm", "density"))[-1])
                height = int(re.findall(r"size:\s*\d+x(\d+)", ui.shell("wm", "size"))[-1])
                ui.shell("wm", "size", f"{2 * density}x{height}")
            ui.shell("settings", "put", "system", "font_scale", scale)
            ui.shell("cmd", "locale", "set-app-locales", APP, "--user", "current", "--locales", language)
            output = instrument(adb, "-e", "multilingual_reader_mode", "home-shortcuts")
            result = re.search(r"^HOME SHORTCUTS PASS (\w+) width=(\d+) font=([0-9.]+) labelled=(true|false) "
                               r"import search appearance settings$", output, re.MULTILINE)
            if not result or result[1] != language.split("-")[0] or float(result[3]) != float(scale):
                raise RuntimeError(f"Missing Home shortcut checks for {language}, font scale {scale}")
            if not tablet and scale == "2.0" and int(result[2]) != 320:
                raise RuntimeError(f"Expected a 320 dp phone, got {result[2]}")
    finally:
        ui.shell("rm", "-f", path)
        ui.shell("settings", "put", "system", "font_scale", "1.0")
        if not tablet:
            ui.shell("wm", "size", "reset")


def verify_shelf_sidebar(adb, assets):
    ui = AndroidUI(adb)
    density = int(re.findall(r"density:\s*(\d+)", ui.shell("wm", "density"))[-1])
    _, height, _ = ui.screen_pixels()
    hide = ("Hide Library Sidebar", "隐藏书架分类", "本棚のサイドバーを隠す")
    show = ("Show Library Sidebar", "显示书架分类", "本棚のサイドバーを表示")
    picker = ("Bookshelf", "书架", "本棚")
    manage = ("Manage Bookshelves", "管理书架", "本棚を管理")
    sources = ("Sources", "书源", "書籍ソース")

    def check_sidebar(expanded, *, compact=False, filtered=False, locale=0):
        def match(nodes):
            controls = {label: node for node in nodes if node.get("package") == APP
                        for label in ui.labels(node) if label}
            if sources[locale] not in controls or (manage if expanded else picker)[locale] not in controls:
                return
            if (picker if expanded else manage)[locale] in controls:
                return
            if compact:
                if any(label in controls for label in hide + show):
                    return
            else:
                toggle = controls.get((hide if expanded else show)[locale])
                if toggle is None:
                    return
                left, top, right, bottom = ui.bounds(toggle)
                if toggle.get("clickable") != "true" or min(right - left, bottom - top) < 48 * density / 160 - 1:
                    raise RuntimeError(f"Sidebar toggle is not a 48 dp control: {toggle.attrib}")
            if filtered:
                if "Format · EPUB" not in controls:
                    return
                cards = [label for label in controls if re.search(r"[,，]\s*(?:TXT|EPUB)(?:[,，]|$)", label)]
                if len(cards) != 1 or not cards[0].startswith("Harbor Reading Log"):
                    return
            return controls

        return ui.wait_for_match(match)

    def restart(locale):
        ui.shell("am", "force-stop", APP)
        ui.shell("cmd", "locale", "set-app-locales", APP, "--user", "current", "--locales", locale)
        ui.launch()
        ui.button("Library", "书库", "ライブラリ")

    try:
        for filename, title in (("zh-hans.epub", "港湾札记"), ("en.epub", "Harbor Reading Log")):
            ui.shell("rm", ui.import_book(assets / filename))
            ui.wait_for(lambda node: any(label.startswith(title) and "EPUB" in label for label in ui.labels(node)))
        check_sidebar(True)
        ui.button("Format · All Formats")
        ui.button("EPUB")
        ui.button("Search")
        ui.tap(ui.wait_for(lambda node: node.get("class") == "android.widget.EditText"))
        ui.shell("input", "text", "Harbor")
        ui.exact("Harbor")
        ui.button("Search")
        expanded = check_sidebar(True, filtered=True)
        ui.tap(expanded[hide[0]])
        collapsed = check_sidebar(False, filtered=True)
        if ui.bounds(expanded["Harbor Reading Log"])[0] <= ui.bounds(collapsed["Harbor Reading Log"])[0]:
            raise RuntimeError("Collapsing the sidebar did not free space for books")
        ui.tap(collapsed[picker[0]])
        ui.exact(*manage)
        ui.button("Want to Read")
        ui.button("Home")
        ui.button("Library")
        ui.button("Want to Read")
        ui.button("All Books")
        check_sidebar(False, filtered=True)
        ui.shell("wm", "size", f"{round(600 * density / 160)}x{height}")
        check_sidebar(False, compact=True, filtered=True)
        ui.shell("wm", "size", "reset")
        check_sidebar(False, filtered=True)
        print("SHELF SIDEBAR PASS search, format, picker, navigation and 600 dp fallback", flush=True)

        ui.open_book("Harbor Reading Log", "EPUB")
        ui.button("Reading Tools")
        ui.button("Contents")
        ui.exact("Close Contents")
        ui.shell("wm", "size", f"{round(600 * density / 160)}x{height}")
        ui.wait_for_match(lambda nodes: True if any("Reading Tools" in ui.labels(node) for node in nodes)
                          and not any("Close Contents" in ui.labels(node) for node in nodes) else None)
        ui.shell("wm", "size", "reset")
        ui.button("Close Contents")
        ui.button("Back")
        ui.button("Back")
        check_sidebar(False, filtered=True)
        print("SHELF SIDEBAR PASS independent reading directory after narrow and wide windows", flush=True)

        restart("zh-Hans")
        ui.tap(check_sidebar(False, locale=1)[show[1]])
        check_sidebar(True, locale=1)
        restart("ja")
        check_sidebar(True, locale=2)
        restart("en")
        ui.shell("settings", "put", "system", "font_scale", "2.0")
        if float(ui.shell("settings", "get", "system", "font_scale")) != 2.0:
            raise RuntimeError("The isolated emulator did not retain 200% system font size")
        ui.shell("wm", "size", f"{round(850 * density / 160)}x{height}")
        check_sidebar(False, compact=True)
        ui.shell("wm", "size", "reset")
        check_sidebar(True)
        print("SHELF SIDEBAR PASS both cold-launch choices, en/zh/ja and 200% text at 850 dp", flush=True)
    finally:
        ui.shell("wm", "size", "reset")
        ui.shell("settings", "put", "system", "font_scale", "1.0")


def verify_shelf_layout(adb, assets, *, tablet, evidence=None):
    ui = AndroidUI(adb)
    samples = {sample["name"]: sample for sample in json.loads((assets / "manifest.json").read_text())}
    for name in ("zh-hans", "en", "ko"):
        for extension in ("txt", "epub"):
            imported = ui.import_book(assets / f"{name}.{extension}")
            title = name if extension == "txt" else samples[name]["title"]
            kind = extension.upper()
            ui.wait_for(lambda node: node.get("package") == APP and any(
                label.startswith(title) and kind in label for label in ui.labels(node)))
            ui.shell("rm", imported)
    density = int(re.findall(r"density:\s*(\d+)", ui.shell("wm", "density"))[-1])
    minimum = 48 * density / 160
    themes = (("Warm Paper", "暖纸书房"), ("Cool Light", "清透浅色"), ("Ink Dark", "墨色夜读"))
    prefix = "tablet" if tablet else "phone"

    def capture_shelf(name):
        if evidence is None:
            return
        with (evidence / f"{prefix}-{name}.png").open("xb") as output:
            subprocess.run([*adb, "exec-out", "screencap", "-p"], stdout=output, check=True, timeout=20)

    for scale in ("1.0", "2.0"):
        size = "standard" if scale == "1.0" else "large"
        ui.shell("settings", "put", "system", "font_scale", scale)
        if float(ui.shell("settings", "get", "system", "font_scale")) != float(scale):
            raise RuntimeError(f"The isolated emulator did not retain font scale {scale}")
        for english, chinese in themes:
            ui.button("Home", "首页")
            ui.button("Settings", "设置")
            ui.button("Library Appearance", "书库外观")
            ui.button(english, chinese)
            ui.button("Close", "关闭")
            ui.button("Library", "书库")
            controls = [ui.exact(*labels) for labels in (
                ("Search", "搜索"), ("View", "显示"), ("Import", "导入"),
            )]
            boxes = [ui.bounds(node) for node in controls]
            for node, (left, top, right, bottom) in zip(controls, boxes):
                if min(right - left, bottom - top) < minimum - 1:
                    raise RuntimeError(f"{scale} {english}: small library toolbar control {ui.labels(node)}: "
                                       f"{right - left} by {bottom - top} px")
            if any(left[2] > right[0] for left, right in zip(boxes, boxes[1:])):
                raise RuntimeError(f"{scale} {english}: library toolbar controls overlap: {boxes}")

            def first_row(nodes):
                cards = [(ui.bounds(node), node.get("content-desc", "")) for node in nodes if node.get("package") == APP
                         and node.get("clickable") == "true"
                         and re.search(r"[,，]\s*(?:TXT|EPUB)(?:[,，]|$)", node.get("content-desc", ""))]
                if cards:
                    top = min(bounds[1] for bounds, _ in cards)
                    return sorted(card for card in cards if card[0][1] == top)

            row = ui.wait_for_match(first_row)
            if not tablet and scale == "1.0":
                favorites = ui.bounds(ui.exact("Favorites Only", "只看收藏"))
                picker = ui.bounds(ui.exact("Bookshelf", "书架"))
                if favorites[1] != picker[1] or favorites[2] > picker[0]:
                    raise RuntimeError(f"{english}: favorites and bookshelf controls did not fit a shared row")
                if min(favorites[3] - favorites[1], picker[3] - picker[1]) < minimum - 1:
                    raise RuntimeError(f"{english}: compact filter controls fell below the minimum touch height")
                print(f"SHELF FILTERS PASS {english} favorites and bookshelf share a row", flush=True)
            card_bounds = [bounds for bounds, _ in row]
            expected = (3 if tablet else 2) if scale == "2.0" else (
                (4 if tablet else 2) if english == "Cool Light" else (5 if tablet else 3))
            if len(row) != expected or any(left[2] > right[0] for left, right in zip(card_bounds, card_bounds[1:])):
                raise RuntimeError(f"{scale} {english}: expected {expected} separate book cards, got {row}")
            theme = english.lower().replace(" ", "-")
            capture_shelf(f"{theme}-{size}")
            ui.tap(controls[1])
            ui.exact("Library View", "书库显示")
            if english == "Warm Paper":
                ui.button("Switch to List", "切换到列表")

                def list_row(nodes):
                    visible = first_row(nodes)
                    if visible and len(visible) == 1 and visible[0][1] == row[0][1]:
                        left, _, right, _ = visible[0][0]
                        if right - left > card_bounds[0][2] - card_bounds[0][0]:
                            return visible
                    return None

                def open_list_book_actions(*, long_press=False):
                    [(bounds, _)] = ui.wait_for_match(list_row)
                    left, top, right, bottom = bounds
                    if long_press:
                        x, y = str((left + right) // 2), str((top + bottom) // 2)
                        ui.shell("input", "swipe", x, y, x, y, "750")
                        return

                    def first_book_actions(node):
                        if node.get("package") != APP or node.get("clickable") != "true":
                            return False
                        description = node.get("content-desc", "")
                        if not (description.startswith("Book actions for ") or description.endswith(" 的书籍操作")):
                            return False
                        x1, y1, x2, y2 = ui.bounds(node)
                        return left <= x1 < x2 <= right and top <= y1 < y2 <= bottom

                    action = ui.wait_for(first_book_actions)
                    x1, y1, x2, y2 = ui.bounds(action)
                    if min(x2 - x1, y2 - y1) < minimum - 1:
                        raise RuntimeError(f"{scale}: list book actions target is too small")
                    ui.tap(action)

                open_list_book_actions()
                ui.button("Add to Favorites", "加入收藏")
                open_list_book_actions()
                ui.button("Remove from Favorites", "移出收藏")
                open_list_book_actions(long_press=True)
                ui.exact("Add to Favorites", "加入收藏")
                ui.shell("input", "keyevent", "KEYCODE_BACK")
                if evidence is not None:
                    ui.wait_for_match(list_row)
                    capture_shelf(f"warm-paper-list-{size}")
                ui.button("View", "显示")
                ui.button("Switch to Covers", "切换到封面")
                ui.wait_for_match(lambda nodes: first_row(nodes) == row)
                print(f"SHELF FAVORITE PASS {scale} same book added and removed in list view", flush=True)
                ui.button("Import", "导入")
                ui.wait_for(lambda node: node.get("package") in ("com.android.documentsui", "com.google.android.documentsui"))
                ui.shell("input", "keyevent", "KEYCODE_BACK")
                ui.wait_for_match(lambda nodes: first_row(nodes) == row)
                print(f"SHELF ACTIONS PASS {scale} list, covers, system import cancel", flush=True)
            else:
                ui.shell("input", "keyevent", "KEYCODE_BACK")
            widths = "/".join(str(right - left) for left, _, right, _ in card_bounds)
            print(f"SHELF LAYOUT PASS {scale} {english} columns={len(row)} card-widths={widths}", flush=True)
    if tablet:
        manage = ("Manage Bookshelves", "管理书架")
        picker = ("Bookshelf", "书架")
        full = ui.bounds(ui.exact(*manage))
        try:
            narrow = round(850 * density / 160)
            _, height, _ = ui.screen_pixels()
            ui.shell("wm", "size", f"{narrow}x{height}")
            ui.button(*picker)
            ui.exact(*manage)
            ui.button("Cancel", "取消")
        finally:
            ui.shell("wm", "size", "reset")
        if ui.bounds(ui.exact(*manage)) != full:
            raise RuntimeError("The bookshelf sidebar did not restore its full-width location")
        print(f"SHELF SIDEBAR PASS 2.0 full-manage-width={full[2] - full[0]} narrow={narrow}px menu", flush=True)

    if evidence is not None:
        ui.shell("settings", "put", "system", "font_scale", "1.0")
        ui.button("Home", "首页")
        ui.button("Settings", "设置")
        ui.button("Library Appearance", "书库外观")
        ui.button("Warm Paper", "暖纸书房")
        ui.button("Close", "关闭")
        # A grid fallback must stay legible with a long mixed-direction title.
        mixed_title = "دليل الميناء — Harbor reading notes 日本語"
        mixed_fixture = assets.parent / f"{mixed_title}.txt"
        shutil.copyfile(assets / "ar-rtl.txt", mixed_fixture)
        try:
            imported = ui.import_book(mixed_fixture)
            ui.wait_for(lambda node: node.get("package") == APP and any(
                label.startswith(mixed_title) and "TXT" in label for label in ui.labels(node)))
            ui.shell("rm", shlex.quote(imported))
            capture_shelf("mixed-rtl-cover")
            print("SHELF MIXED RTL COVER PASS full title remains accessible", flush=True)
        finally:
            mixed_fixture.unlink(missing_ok=True)
        ui.button("Home", "首页")
        ui.exact("Settings", "设置")
        capture_shelf("home")
        ui.button("Settings", "设置")
        ui.exact("Library Appearance", "书库外观")
        capture_shelf("settings")
        ui.button("Close", "关闭")
        ui.button("Sources", "书源")
        ui.exact("Subscriptions", "订阅")
        capture_shelf("sources")
        ui.button("Downloads", "下载")
        ui.exact("No downloads", "暂无下载")
        capture_shelf("downloads-empty")
        ui.button("Library", "书库")
        ui.button("Import", "导入")
        ui.wait_for(lambda node: node.get("package") in ("com.android.documentsui", "com.google.android.documentsui"))
        capture_shelf("import")
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        ui.open_book("en", "TXT")
        ui.wait_for(lambda node: any(samples["en"]["first"] in label for label in ui.labels(node)))
        capture_shelf("reader")
        ui.button("Cloud sync", "阅读云同步")
        ui.exact("Sync Tasks", "同步清单")
        ui.exact("Sign in to view sync tasks", "登录后查看同步清单")
        capture_shelf("reader-sync-queue-signed-out")
        ui.button("Sign in to sync your library and reading records", "登录后可同步书架和阅读记录")
        ui.exact("Sign in or register with WorkOS", "通过 WorkOS 登录或注册")
        capture_shelf("reader-cloud-account")
        ui.button("Close", "关闭")
        ui.button("Back", "返回")
        def reader_tool(*labels):
            def control(nodes):
                for node in nodes:
                    if any(label in labels for label in ui.labels(node)):
                        return node, True
                for node in nodes:
                    if any(label.startswith(("Reading Tools", "阅读工具")) for label in ui.labels(node)):
                        return node, False
                return None
            selected, expanded = ui.wait_for_match(control)
            ui.tap(selected)
            if not expanded:
                ui.button(*labels)
        reader_tool("Contents", "目录")
        ui.wait_for(lambda node: any(samples["en"]["headings"][0] in label for label in ui.labels(node)))
        capture_shelf("contents")
        if tablet:
            ui.button("Close Contents", "关闭目录")
        else:
            ui.shell("input", "keyevent", "KEYCODE_BACK")
        reader_tool("Find", "查找")
        ui.wait_for(lambda node: node.get("class") == "android.widget.EditText")
        capture_shelf("search")
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        reader_tool("Annotations", "标注")
        ui.exact("Add Bookmark", "添加书签")
        capture_shelf("bookmarks-notes")
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        reader_tool("Translate", "翻译")
        ui.exact("Source language", "源语言")
        capture_shelf("translation")
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        # Android Back collapses the expanded reader tools before leaving the book.
        ui.button("Back", "返回")
        destination = ui.exact("Library", "书库", "Back", "返回")
        if any(label in ("Back", "返回") for label in ui.labels(destination)):
            ui.tap(destination)
        ui.exact("Library", "书库")
        pdf = assets.parent / "mobile-duplicate-page-labels.pdf"
        imported = ui.import_book(pdf)
        ui.open_book(pdf.stem, "PDF")
        ui.shell("rm", imported)
        reader_tool("OCR")
        ui.exact("Recognition Language", "识别语言")
        capture_shelf("ocr")
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        print("PARITY PAGE EVIDENCE PASS", flush=True)


def check_phone_folio(left, center, right, density):
    minimum = round(48 * density / 160)
    if any(x2 - x1 < minimum or y2 - y1 < minimum for x1, y1, x2, y2 in (left, center, right)):
        raise RuntimeError("Phone reader footer has an undersized touch target")
    if not (left[2] <= center[0] < center[2] <= right[0] and
            abs((center[0] - left[0]) - (right[2] - center[2])) <= 2 and
            center[2] - center[0] > (right[2] - left[0]) / 2 and
            max(left[1], center[1], right[1]) < min(left[3], center[3], right[3])):
        raise RuntimeError(f"Phone folio is not centered between the controls: {left}, {center}, {right}")


def verify_navigation_tint(ui, *, finished=False, compact=False):
    """Compare the painted glyphs as well as the accessibility enabled flags."""
    previous = ("Previous Page", "上一页", "Previous Chapter", "上一章")
    forward = ("Finished", "已读完") if finished else ("Next Page", "下一页", "Next Chapter", "下一章")

    def controls(nodes):
        def find(labels):
            return next((node for node in nodes if node.get("package") == APP and
                         any(label in labels for label in ui.labels(node))), None)
        back, ahead = find(previous), find(forward)
        if back is None or ahead is None:
            return None
        enabled, disabled = (back, ahead) if finished else (ahead, back)
        if enabled.get("enabled") == "true" and disabled.get("enabled") == "false":
            folio = next((node for node in nodes if node.get("package") == APP and
                          node.get("clickable") == "true" and re.match(r"^\d+ / \d+", node.get("text", ""))), None)
            if not compact or folio is not None:
                return enabled, disabled, folio
        return None

    enabled, disabled, folio = ui.wait_for_match(controls)
    if compact:
        density = int(re.findall(r"density:\s*(\d+)", ui.shell("wm", "density"))[-1])
        left, right = sorted((ui.bounds(enabled), ui.bounds(disabled)))
        check_phone_folio(left, ui.bounds(folio), right, density)
    width, height, pixels = ui.screen_pixels()

    def ink(node):
        if compact and node.get("class") != "android.widget.ImageButton":
            raise RuntimeError("Expected a compact reader icon")
        left, top, right, bottom = ui.bounds(node)
        if not (0 <= left < right <= width and 0 <= top < bottom <= height):
            raise RuntimeError(f"Reader action out of bounds: {ui.bounds(node)}")
        # Both actions sit on the same solid toolbar. Use the strongest foreground pixels
        # so the proportions of antialiased edges in different labels do not affect the test.
        brightest, darkest = 0, 765
        for y in range(top, bottom):
            for x in range(left, right):
                index = 4 * (y * width + x)
                intensity = pixels[index] + pixels[index + 1] + pixels[index + 2]
                brightest = max(brightest, intensity)
                darkest = min(darkest, intensity)
        return brightest - darkest

    active, inactive = ink(enabled), ink(disabled)
    if active < 150 or not active * 0.40 < inactive < active * 0.86:
        raise RuntimeError(f"Indistinct or absent reader actions, enabled={active}, disabled={inactive}")
    print(f"NAVIGATION PASS {disabled.get('class')} {ui.labels(disabled)} "
          f"enabled={active}, disabled={inactive}", flush=True)


def verify_reader_appearance(adb, assets, *, system_only=False, compact_check=False):
    ui = AndroidUI(adb)
    samples = {sample["name"]: sample for sample in json.loads((assets / "manifest.json").read_text())}
    books = []
    for name, kind in (("ar-rtl", "TXT"), ("ja-vertical", "EPUB")):
        sample = samples[name]
        title = name if kind == "TXT" else sample["title"]
        books.append((f"{name}.{kind.lower()}", title, kind, sample["first"]))
    for filename, title, kind, marker in books:
        path = ui.import_book(assets / filename)
        ui.open_book(title, kind)
        ui.wait_for(lambda node: any(marker in label for label in ui.labels(node)))
        ui.shell("rm", path)
        ui.shell("input", "keyevent", "KEYCODE_BACK")

    def sample_paper(rgb):
        width, height, pixels = ui.screen_pixels()
        expected = bytes.fromhex(rgb)
        rows = range(height // 4, height * 3 // 4, 8)
        columns = range(width // 4, width * 3 // 4, 8)
        offsets = ((y * width + x) * 4 for y in rows for x in columns)
        return tuple(pixels[offset:offset + 3] == expected for offset in offsets)

    opening_masks = {}

    def check_paper(filename, mode, rgb, marker):
        deadline = time.monotonic() + 20
        while True:
            try:
                ui.wait_for(lambda node: any(marker in label for label in ui.labels(node)))
            except RuntimeError as error:
                paper = sample_paper(rgb)
                reference = opening_masks.get(filename)
                if reference and len(reference) == len(paper):
                    overlap = sum(not before and not after for before, after in zip(reference, paper))
                    union = sum(not before or not after for before, after in zip(reference, paper))
                    print(f"APPEARANCE DIAGNOSTIC {filename} {mode}: "
                          f"non-paper sample overlap {overlap}/{union} against the verified opening", flush=True)
                raise RuntimeError(f"{filename} / {mode}: opening {marker!r} was absent; "
                                   f"#{rgb} covers {sum(paper)}/{len(paper)} central samples") from error
            paper = sample_paper(rgb)
            matches, sampled = sum(paper), len(paper)
            if matches > sampled // 2:
                if system_only and filename.endswith(".epub") and mode == "system light":
                    opening_masks[filename] = paper
                print(f"APPEARANCE PASS {filename} {mode} #{rgb} "
                      f"{matches}/{sampled} central samples; opening={marker}", flush=True)
                return
            if time.monotonic() >= deadline:
                raise RuntimeError(f"{filename} / {mode}: #{rgb} covers {matches}/{sampled} central samples")

    if system_only:
        def choose_paper(english, chinese):
            def tool_control(nodes):
                toggle = None
                for node in reversed(nodes):
                    if node.get("package") != APP:
                        continue
                    labels = ui.labels(node)
                    if any(label in ("Layout", "排版") for label in labels):
                        return node, True
                    if any(label in ("Reading Tools", "阅读工具") for label in labels):
                        toggle = node
                return (toggle, False) if toggle is not None else None

            control, ready = ui.wait_for_match(tool_control)
            ui.tap(control)
            if not ready:
                ui.button("Layout", "排版")
            ui.button("Paper Color", "纸色")
            ui.button(english, chinese)

        for filename, title, kind, marker in books:
            ui.shell("cmd", "uimode", "night", "no")
            ui.open_book(title, kind)
            check_paper(filename, "system light", "fffdf7", marker)
            ui.shell("cmd", "uimode", "night", "yes")
            check_paper(filename, "live system dark", "252f29", marker)
            choose_paper("Sepia", "护眼")
            check_paper(filename, "independent sepia", "f3e6cc", marker)
            ui.shell("cmd", "uimode", "night", "no")
            check_paper(filename, "independent sepia after live system light", "f3e6cc", marker)
            choose_paper("Match Library", "跟随书库")
            check_paper(filename, "system light restored", "fffdf7", marker)
            ui.button("Reading Tools", "阅读工具")
            ui.button("Back", "返回")
        return

    def appearances():
        ui.button("Settings", "设置")
        ui.button("Library Appearance", "书库外观")

    for english, chinese, rgb in (
        ("Warm Paper", "暖纸书房", "fffdf7"),
        ("Cool Light", "清透浅色", "f9fcff"),
        ("Ink Dark", "墨色夜读", "252f29"),
    ):
        ui.button("Home", "首页")
        appearances()
        ui.button(english, chinese)
        # Wait for the rebuilt shelf before closing the process that writes the setting.
        ui.button("Close", "关闭")
        ui.exact("Settings", "设置")
        ui.shell("am", "force-stop", APP)
        if subprocess.run([*adb, "shell", "pidof", APP], timeout=10, capture_output=True).stdout.strip():
            raise RuntimeError("Force-stop left the appearance test process running")
        ui.launch()
        ui.button("Home", "首页")
        appearances()
        ui.wait_for(lambda node: node.get("checked") == "true" and
                    any(label in (english, chinese) for label in ui.labels(node)))
        ui.shell("input", "keyevent", "KEYCODE_BACK")
        ui.button("Close", "关闭")
        ui.button("Library", "书库")
        for filename, title, kind, marker in books:
            ui.open_book(title, kind)
            ui.wait_for(lambda node: any(marker in label for label in ui.labels(node)))
            check_paper(filename, english, rgb, marker)
            verify_navigation_tint(ui, compact=compact_check)
            ui.shell("input", "keyevent", "KEYCODE_BACK")

    # Check both ends of one book, including the transition from an enabled finish
    # action to a disabled checkmark. Restart so compact controls use the new font scale.
    try:
        if compact_check:
            ui.shell("am", "force-stop", APP)
            ui.shell("settings", "put", "system", "font_scale", "2.0")
            ui.launch()
            ui.button("Library", "书库")
        ui.open_book("ar-rtl", "TXT")
        verify_navigation_tint(ui, compact=compact_check)
        folio = ui.wait_for(lambda node: re.match(r"^(?:1[–-])?\d+ / \d+", node.get("text", "")))
        ui.go_to_page(folio, folio.get("text").splitlines()[0].split(" / ")[-1])
        ui.button("Mark as Finished", "标为读完")
        verify_navigation_tint(ui, finished=True, compact=compact_check)
    finally:
        if compact_check:
            ui.shell("settings", "put", "system", "font_scale", "1.0")


def install_replacement_apk(adb, replacement):
    run(*adb, "install", "-r", str(replacement))
    ui = AndroidUI(adb)
    installed, = ui.shell("pm", "path", APP).splitlines()
    device_hash = ui.shell("sha256sum", installed.removeprefix("package:")).split()[0]
    if device_hash != hashlib.sha256(replacement.read_bytes()).hexdigest():
        raise RuntimeError("Installed APK does not match the replacement package")
    print(f"Installed replacement SHA-256 {device_hash}", flush=True)


def capture_cold_failure(adb, destination, profile):
    """Save a screenshot and the last UIAutomator dump before emulator teardown."""
    try:
        destination.mkdir(parents=True, exist_ok=True)
    except OSError as error:
        print(f"Could not create cold reopen evidence directory: {error}", file=sys.stderr)
        return
    for name, command in (
        ("screen.png", ("exec-out", "screencap", "-p")),
        ("last-ui.xml", ("exec-out", "cat", "/sdcard/seareader-qa.xml")),
    ):
        try:
            data = subprocess.check_output([*adb, *command], timeout=10)
            path = destination / f"{profile}-{name}"
            with path.open("xb") as output:
                output.write(data)
            print(f"Cold reopen failure evidence: {path}", file=sys.stderr)
        except (OSError, subprocess.SubprocessError) as error:
            print(f"Could not capture {name} for {profile}: {error}", file=sys.stderr)


def require_vertical_original(node, expected):
    # Match the complete printed label, never a device page number or a chapter title.
    detail = node.get("text", "").partition("\n")[2].split(" · ", 1)[0]
    if detail not in {f"Original {expected}", f"原书 {expected}", f"原書 {expected}"}:
        raise RuntimeError(f"Expected vertical EPUB original page {expected}, got {detail!r}")


def require_restored_folio(filename, before, after, *, upgrade, strict):
    # Both values come from show_folio(last=True). A new edition of the
    # layout engine may intentionally change pagination across an upgrade.
    if (strict or not upgrade) and before != after:
        raise RuntimeError(f"{filename}: final folio changed from {before} to {after}")


def verify_cold_reopen(adb, assets, *, large_text=False, install_replacement=None, evidence=None,
                       verify_upgrade_session=False, verify_upgrade_bookmarks=False, verify_upgrade_annotations=False,
                       upgrade_all_languages=False, verify_upgrade_folios=False):
    ui = AndroidUI(adb)

    def capture_page(filename, phase):
        if evidence is None:
            return
        page = subprocess.check_output([*adb, "exec-out", "screencap", "-p"], timeout=20)
        if not page.startswith(bytes.fromhex("89504e470d0a1a0a")) or not page.endswith(bytes.fromhex("49454e44ae426082")):
            raise RuntimeError(f"Incomplete screenshot for {filename} {phase}")
        with (evidence / f"{filename}-{phase}.png").open("xb") as output:
            output.write(page)

    def show_folio(marker=None, last=False):
        if marker is not None:
            ui.wait_for(lambda node: node.get("package") == APP and
                        any(marker in label for label in ui.labels(node)))
        def matches_folio(node):
            folio = re.match(r"(?:\d+[–-])?(\d+) / (\d+)(?:\n|$)", node.get("text", ""))
            return folio and (not last or folio[1] == folio[2])
        node = ui.wait_for(matches_folio)
        return node, node.get("text").split("\n")[0]

    def show_large_text_ending(marker):
        _, final_folio = show_folio(last=True)
        def match_ending(nodes):
            leaves = [tuple(label.rstrip() for label in ui.labels(node))
                      for node in nodes if node.get("package") == APP]
            for index in range(len(marker)):
                suffix = marker[index:]
                suffix_leaves = {leaf for leaf, labels in enumerate(leaves)
                                 if any(label.endswith(suffix) for label in labels)}
                if suffix_leaves:
                    prefix = marker[:index].rstrip()
                    same_spread = any(leaf not in suffix_leaves and any(label.endswith(prefix) for label in labels)
                                      for leaf, labels in enumerate(leaves))
                    return suffix, same_spread
            return None

        suffix, same_spread = ui.wait_for_match(match_ending)
        # Repagination can put the split at a space that the accessibility text trims.
        prefix = marker[:len(marker) - len(suffix)].rstrip()
        if prefix and not same_spread:
            ui.button("Previous Page", "上一页")
            ui.wait_for(lambda candidate: candidate.get("package") == APP and
                        any(label.rstrip().endswith(prefix) for label in ui.labels(candidate)))
            ui.button("Next Page", "下一页")
            _, final_folio = show_folio(suffix, last=True)
        return final_folio, suffix

    def open_reader_action(*names):
        def action_or_tools(nodes):
            for labels, opens_toolbar in ((names, False), (("Reading Tools", "阅读工具"), True)):
                for node in reversed(nodes):
                    if any(label.startswith(labels) for label in ui.labels(node)):
                        return node, opens_toolbar
            return None

        node, opens_toolbar = ui.wait_for_match(action_or_tools)
        ui.tap(node)
        if opens_toolbar:
            ui.button(*names)

    def read_to_end(sample, kind):
        filename = f"{sample['name']}.{kind.lower()}"
        title = sample["name"] if kind == "TXT" else sample["title"]
        path = ui.import_book(assets / filename)
        ui.open_book(title, kind)
        progress, first = show_folio(sample["first"])
        if filename == "ja-vertical.epub" and install_replacement is None:
            require_vertical_original(progress, "12")
        capture_page(filename, "opening")
        if verify_upgrade_bookmarks:
            open_reader_action("More", "更多")
            ui.button("Add Bookmark", "添加书签")
            progress, first = show_folio(sample["first"])
        ui.go_to_page(progress, first.split(" / ")[-1])
        ending = sample["last"]
        if not large_text:
            last_node, last = show_folio(ending, last=True)
            if filename == "ja-vertical.epub" and install_replacement is None:
                require_vertical_original(last_node, "23")
            last_marker = ending
        else:
            last, last_marker = show_large_text_ending(ending)
        pid = ui.shell("pidof", APP)
        if not pid:
            raise RuntimeError(f"No process while reading {filename}")
        ui.stop_after_reading()
        if subprocess.run([*adb, "shell", "pidof", APP], timeout=10, capture_output=True).stdout.strip():
            raise RuntimeError(f"Force-stop left the process running for {filename}")
        ui.shell("rm", path)
        if install_replacement is not None:
            print(f"UPDATE PREPARED {filename} {last}", flush=True)
        return filename, title, kind, last, ending, last_marker, pid, sample["first"], sample["headings"][0]

    def verify_retained(fixture):
        filename, title, kind, last, ending, last_marker, pid, first_marker, heading = fixture
        ui.launch()
        ui.button("Library", "书库")
        if upgrade_all_languages:
            def row_or_container(nodes):
                for node in reversed(nodes):
                    if node.get("package") == APP and any(
                        label == title or (label.startswith(title) and kind in label)
                        for label in ui.labels(node)
                    ):
                        return node, True
                best = None
                best_area = 0
                for node in nodes:
                    if node.get("package") == APP and node.get("scrollable") == "true":
                        bounds = ui.bounds(node)
                        height = bounds[3] - bounds[1]
                        if height > 200:
                            area = (bounds[2] - bounds[0]) * height
                            if area > best_area:
                                best_area = area
                                best = node
                if best is not None:
                    return best, False
                return None

            for attempt in range(13):
                node, is_book = ui.wait_for_match(row_or_container)
                if is_book:
                    ui.tap(node)
                    break
                left, top, right, bottom = ui.bounds(node)
                x = (left + right) // 2
                height = bottom - top
                if attempt >= 6:
                    start_y = top + height // 4
                    end_y = top + height * 3 // 4
                else:
                    start_y = top + height * 3 // 4
                    end_y = top + height // 4
                if attempt < 12:
                    ui.shell("input", "swipe", str(x), str(start_y), str(x), str(end_y), "350")
            else:
                raise RuntimeError(f"Book {title!r} not found after scrolling")
        else:
            ui.open_book(title, kind)
        restored_node, restored = show_folio(last_marker, last=True)
        if filename == "ja-vertical.epub":
            require_vertical_original(restored_node, "23")
        process = subprocess.run([*adb, "shell", "pidof", APP], timeout=10, capture_output=True, text=True)
        new_pid = process.stdout.strip()
        if process.returncode:
            raise RuntimeError(f"{filename}: pidof failed after reopening folio {restored} "
                               f"(exit {process.returncode}): {process.stderr.strip()}")
        if not new_pid or new_pid == pid:
            raise RuntimeError(f"{filename}: process {pid} → {new_pid}, folio {last} → {restored}")
        require_restored_folio(filename, last, restored, upgrade=install_replacement is not None,
                               strict=verify_upgrade_folios)
        if install_replacement is None:
            capture_page(filename, "restored")
            split = f" final-page suffix={last_marker}" if last_marker != ending else ""
            print(f"COLD PASS {filename} {restored} ending={ending}{split}", flush=True)
        else:
            print(f"UPDATE PASS {filename} {last} → {restored} ending={ending}", flush=True)
        if verify_upgrade_bookmarks:
            open_reader_action("Annotations", "标注")
            # Match the bookmark exactly, excluding highlights and notes on the same page.
            ui.button("Page 1", "第 1 页", f"Page 1 · {heading}", f"第 1 页 · {heading}")
            ui.button("Go to Original", "跳转")
            # Annotated text can be split across separate accessibility nodes.
            # The annotation instrument verifies the original text ranges separately.
            bookmark_node, opening = show_folio(None if verify_upgrade_annotations else first_marker)
            if filename == "ja-vertical.epub":
                require_vertical_original(bookmark_node, "12")
                print("UPDATE ORIGINAL PASS bookmark 12", flush=True)
            if not re.match(r"^1(?:[–-]\d+)? / ", opening):
                raise RuntimeError(f"{filename}: bookmark returned to {opening}, expected the opening page")
            print(f"UPDATE BOOKMARK PASS {filename} {opening}", flush=True)
        if verify_upgrade_annotations:
            # Exercise the note independently of the bookmark on the same page.
            if verify_upgrade_bookmarks:
                progress, _ = show_folio()
                ui.go_to_page(progress, restored.split(" / ")[-1])
                end_node, _ = show_folio(last_marker, last=True)
                if filename == "ja-vertical.epub":
                    require_vertical_original(end_node, "23")
                    print("UPDATE ORIGINAL PASS return 23", flush=True)
            open_reader_action("Annotations", "标注")
            # Wait for the dialog's editor to own input before sending ADB key events.
            # An early burst can be truncated while the IME is attaching.
            def editor(node):
                return node.get("package") == APP and node.get("class") == "android.widget.EditText"

            ui.tap(ui.wait_for(editor))
            ui.wait_for(lambda node: editor(node) and node.get("focused") == "true")
            ui.shell("input", "text", "Up")
            ui.wait_for(lambda node: editor(node) and node.get("focused") == "true" and node.get("text") == "Up")
            ui.shell("input", "text", "grade")
            note = f"Upgrade annotation QA · {title}"
            ui.wait_for(lambda node: editor(node) and node.get("text") == "Upgrade")
            ui.tap(ui.wait_for(lambda node: note in node.get("text", "")))
            ui.wait_for(lambda node: node.get("text", "").endswith("\n\n" + note))
            ui.button("Go to Original", "跳转")
            note_node, located = show_folio()
            if filename == "ja-vertical.epub":
                require_vertical_original(note_node, "12")
                print("UPDATE ORIGINAL PASS note 12", flush=True)
            if not re.match(r"^1(?:[–-]\d+)? / ", located):
                raise RuntimeError(f"{filename}: upgraded note returned to {located}, expected the opening page")
            print(f"UPDATE NOTE PASS {filename} {located}", flush=True)
        ui.stop_after_reading()

    samples = json.loads((assets / "manifest.json").read_text())
    if install_replacement is None:
        for sample in samples:
            for kind in ("TXT", "EPUB"):
                verify_retained(read_to_end(sample, kind))
        return

    if upgrade_all_languages:
        expected_names = ["zh-hans", "en", "ko", "zh-hant-big5", "ja-vertical", "ar-rtl"]
        actual_names = [sample["name"] for sample in samples]
        if sorted(actual_names) != sorted(expected_names):
            raise RuntimeError("Upgrade fixtures must contain each language exactly once")
        prepared = [
            read_to_end(sample, kind)
            for sample in samples
            for kind in ("TXT", "EPUB")
        ]
        if len({fixture[0] for fixture in prepared}) != 12:
            raise RuntimeError("Upgrade fixtures must produce 12 distinct filenames")
    else:
        kinds = {"zh-hant-big5": "TXT", "ar-rtl": "TXT", "ja-vertical": "EPUB"}
        prepared = [read_to_end(sample, kinds[sample["name"]]) for sample in samples if sample["name"] in kinds]
        if len(prepared) != len(kinds):
            raise RuntimeError("Missing upgrade fixtures")
    if verify_upgrade_session:
        instrument(adb, "-e", "multilingual_reader_mode", "cloud-upgrade-seed")
    if verify_upgrade_annotations:
        seed_mode = "annotation-upgrade-all-seed" if upgrade_all_languages else "annotation-upgrade-seed"
        output = instrument(adb, "-e", "multilingual_reader_mode", seed_mode)
        if "ANDROID UPGRADE ANNOTATIONS SEEDED" not in output:
            raise RuntimeError("The old version did not save the test annotations")
    install_replacement()
    if verify_upgrade_annotations:
        restore_mode = "annotation-upgrade-all-restore" if upgrade_all_languages else "annotation-upgrade-restore"
        output = instrument(adb, "-e", "multilingual_reader_mode", restore_mode)
        if "ANDROID UPGRADE ANNOTATIONS RESTORED" not in output:
            raise RuntimeError("The new version did not restore the test annotations")
    if verify_upgrade_session:
        output = instrument(adb, "-e", "multilingual_reader_mode", "cloud-upgrade-restore")
        if "ANDROID CLOUD UPGRADE SESSION RESTORED" not in output:
            raise RuntimeError("Upgrade did not verify the restored cloud session")
    for fixture in (reversed(prepared) if upgrade_all_languages else prepared):
        verify_retained(fixture)


def verify_study_cards(adb, assets, *, choose_single_page):
    ui = AndroidUI(adb)

    def folio(pattern, chapter):
        node = ui.wait_for(lambda node: re.match(pattern, node.get("text", "")) and
                           chapter in node.get("text", ""))
        return node.get("text").splitlines()[0]

    def text(marker):
        ui.wait_for(lambda node: marker in node.get("text", ""))

    for layout in ("vertical", "fixed"):
        filename = f"mobile-epub-glossary-{layout}.epub"
        source = ui.import_book(assets / filename)
        ui.open_book(f"Harbor Notes ({layout})", "EPUB")
        tools = ui.wait_for(lambda node: any(
            label.startswith(("Reading Tools", "阅读工具")) for label in ui.labels(node)
        ))
        ui.tap(tools)
        if choose_single_page:
            ui.button("Layout", "排版")
            ui.button("Reading Layout", "阅读布局")
            ui.button("Single Page", "单页")
        opening = folio(r"^1 / \d+\n", "Chapter 1: The Lighthouse")
        ui.button("Annotations", "标注")
        ui.button("Study Cards", "学习卡片")
        ui.exact("Card 1 of 3", "第 1 张，共 3 张")
        ui.exact("Tide Ledger")
        ui.button("Show Definition", "显示释义")
        text("A daily record of the tides.")
        text("Kept at the harbor.")
        ui.button("Next Card", "下一张")
        ui.exact("Card 2 of 3", "第 2 张，共 3 张")
        ui.exact("Harbor Register")
        ui.button("Next Card", "下一张")
        ui.exact("Card 3 of 3", "第 3 张，共 3 张")
        ui.exact("Sounding")
        ui.button("Show Definition", "显示释义")
        text("A measurement of water depth.")
        ui.button("Previous Card", "上一张")
        ui.exact("Harbor Register")
        ui.button("Go to Original", "跳转")
        destination_pattern = r"^2 / \d+\n" if layout == "fixed" else r"^(?:[2-9]|[1-9]\d+) / \d+\n"
        destination = folio(destination_pattern, "Chapter 2: The Tide Ledger")
        ui.button("Return to Previous Location", "返回原位")
        restored = folio(r"^1 / \d+\n", "Chapter 1: The Lighthouse")
        if restored != opening:
            raise RuntimeError(f"{filename}: did not return to the opening folio {opening}")
        ui.shell("am", "force-stop", APP)
        ui.shell("rm", source)
        print(f"STUDY CARDS PASS {filename} folios={opening} → {destination} → {restored}", flush=True)


def enable_talkback(adb):
    ui = AndroidUI(adb)
    package = "com.google.android.marvin.talkback"
    installed = ui.shell("pm", "list", "packages", package).splitlines()
    if f"package:{package}" not in installed:
        raise RuntimeError("The isolated profile does not include TalkBack")
    ui.shell("settings", "put", "secure", "enabled_accessibility_services", f"{package}/.TalkBackService")
    ui.shell("settings", "put", "secure", "accessibility_enabled", "1")
    ui.shell("settings", "put", "secure", "touch_exploration_enabled", "1")
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        state = ui.shell("dumpsys", "accessibility", timeout=10)
        if re.search(r"Bound services:[^\n]*label=TalkBack\b", state) and "touchExplorationEnabled=true" in state:
            return ui
        time.sleep(0.5)
    raise RuntimeError("TalkBack did not bind with touch exploration enabled")


def wait_for_test_launcher(ui, *, wait_for_fonts=False):
    # A freshly booted API 35 image may show a System UI ANR over the launcher.
    # Only handle that exact system dialog, before SeaReader has been launched.
    def focused_window():
        return next((s for s in ui.shell("dumpsys", "window").splitlines() if "mCurrentFocus=" in s), "")

    system_dialog = "Application Not Responding: com.android.systemui}"
    ready_since = None
    # On the API 35 Google tablet a Play services restart can kill the reader
    # through FontsProvider even after Launcher becomes responsive.
    provider_pid = None
    stable_seconds = 65 if wait_for_fonts else 3
    deadline = time.monotonic() + (240 if wait_for_fonts else 120)
    while time.monotonic() < deadline:
        if wait_for_fonts:
            pid = next((line.split()[1] for line in ui.shell("ps", "-A").splitlines()
                        if line.endswith(" com.google.android.gms.persistent")), None)
            if pid != provider_pid:
                ready_since = None
                provider_pid = pid
        focused = focused_window()
        if (not wait_for_fonts or provider_pid) and re.search(r"com\.(?:google\.android\.apps\.nexuslauncher|android\.launcher3)/", focused):
            if ready_since is None:
                ready_since = time.monotonic()
            if time.monotonic() - ready_since >= stable_seconds:
                print("Android launcher ready for native UI checks", flush=True)
                return
        else:
            ready_since = None
            if system_dialog in focused:
                # A second System UI dialog can take focus again 15–20 s after
                # the first disappears. Keep the normal boot path short.
                stable_seconds = max(stable_seconds, 30)
                # The dialog may already have gone away while the hierarchy was loading.
                # Return False on the first usable dump so we check window focus again.
                try:
                    wait = ui.wait_for_match(lambda nodes: next((node for node in nodes
                        if node.get("package") == "android" and
                        (node.get("resource-id") == "android:id/aerr_wait" or
                         node.get("text", "").casefold() in {"wait", "等待"})), False))
                except RuntimeError:
                    # System UI can recover while the first accessibility dump still times out.
                    # Check focus again. An unresponsive launcher still fails at the deadline.
                    time.sleep(2)
                    continue
                if wait is not False and system_dialog in focused_window():
                    print("Waiting for the emulator's System UI to respond", flush=True)
                    ui.tap(wait)
        time.sleep(1)
    raise RuntimeError(f"Android launcher did not settle before instrumentation: {focused_window()}")


def verify_profile(work, sdk, key, env, *args, **kwargs):
    # The next device needs free space at boot. Keep shared packages and evidence
    # in work, but release this AVD only after the emulator has been reaped.
    with tempfile.TemporaryDirectory(prefix=f"{key}-", dir=work) as home:
        avds = Path(home) / "avd"
        avds.mkdir()
        profile_env = dict(env, ANDROID_AVD_HOME=str(avds), ANDROID_EMULATOR_HOME=home)
        return run_profile(work, sdk, key, profile_env, *args, **kwargs)


def run_profile(work, sdk, key, env, signed, samples, cold_assets=None, study_assets=None, *,
                   pdf_outline_position_only=False, large_text=False, appearance_only=False,
                   system_theme_only=False, theme_accessibility_only=False, talkback_split_focus_only=False,
                   direction_only=False, horizontal_selection=False, page_roundtrip=False, spread_roundtrip=False,
                   vertical_reflow_only=False, epub_illustration_viewer_only=False, large_txt_index_only=False,
                   measured_txt_only=False, authored_epub_direction_only=False,
                   large_txt_import_only=False, import_integrity_only=False, system_split_assets=None,
                   split_large_text=False, replacement=None,
                   split_archive=None, upgrade_to_splits=False, verify_upgrade_session=False,
                   verify_upgrade_bookmarks=False, verify_upgrade_annotations=False,
                   upgrade_all_languages=False, verify_upgrade_folios=False,
                   bundletool=None, native_only=False, reading_display_only=False,
                   flow_defaults_only=False, download_port=None, cross_page_directory=None, cross_page_return=None,
                   kindlegen_port=None, epub_system_exchange_only=False, epub_exchange_output=None,
                   catalog_assets=None, wifi_policy=False,
                   image_ocr_files_only=False, mixed_files_import_only=False, mixed_files_share_only=False,
                   import_visibility_only=False, translation_only=False, talkback_theme_only=False,
                   talkback_text_focus_only=False, talkback_shelf_actions_only=False,
                   shelf_sidebar_only=False, shelf_layout_assets=None, shelf_evidence=None,
                   epub_link_accessibility_only=False, epub_footnote_styles_only=False,
                   localized_preview_only=False, shelf_favorite_viewport=False, home_resume_cards_only=False, reread_restart_only=False,
                   home_shortcuts_assets=None,
                   cold_failure_evidence=None, reader_evidence=None, pending_reader_back_only=False,
                   cloud_account_switch_only=False, cloud_shelf_evidence=None, bookmark_relay_port=None,
                   reading_goals_only=False, annual_goals_only=False,
                   cloud_offline_sign_out_only=False, cloud_browser_only=False, alternate_browser_apk=None,
                   catalog_refresh_position_only=False, catalog_offline_only=False,
                   catalog_return_focus_only=False, catalog_download_actions_only=False,
                   download_faults_only=False, series_overview_viewport_only=False, shelf_batch_actions_only=False,
                   manage_shelf_only=False,
                   reader_find_continuity_only=False, pdf_find_step_only=False, epub_printed_find_only=False,
                   shelf_arrival_expiry_only=False, continuous_source_sync_only=False, chapter_reading_order_only=False,
                   directory_scroll_only=False, reader_bookmark_controls_only=False, large_page_note_only=False,
                   reader_interactions=False,
                   selected_text_find_only=False, selection_copy_with_source_only=False,
                   saved_excerpt_copy_only=False,
                   ocr_find_invalidation_only=False,
                   reflowable_note_retry_only=False, annotation_drafts_only=False,
                   reflowable_annotation_styles_only=False, selected_text_note_only=False, direct_selection_note_only=False,
                   inline_selection_note_only=False, vertical_inline_note_only=False, vertical_authored_scroll_note_only=False,
                   vertical_finish_only=False,
                   pdf_selection_note_only=False, fixed_epub_geometry_note_only=False, fixed_epub_selection_note_only=False,
                   fixed_epub_fragments_only=False, fixed_epub_rotation_only=False,
                   fixed_svg_viewport_only=False, fixed_svg_selection_note_only=False, fixed_svg_vertical_decoration_only=False,
                   talkback_fixed_note_actions_only=False,
                   vertical_dock_accessibility_diagnostic=False):
    device, version, _ = PROFILES[key]
    tablet = device == "pixel_tablet"
    name = f"SeaReader_{key}_{work.name.rsplit('-', 1)[-1]}"
    avdmanager = sdk / "cmdline-tools/latest/bin/avdmanager"
    run(str(avdmanager), "create", "avd", "--name", name, "--device", device,
        "--package", system_image_package(key),
        input="no\n", text=True, env=env)
    config = Path(env["ANDROID_AVD_HOME"]) / f"{name}.avd/config.ini"
    config.write_text(re.sub(r"^disk.dataPartition.size\s*=.*$", "disk.dataPartition.size=2G",
                             config.read_text(), flags=re.MULTILINE))
    prepare_temporary_userdata(sdk, key, config.parent)

    log = work / f"{key}-emulator.log"
    with emulator_port() as port, log.open("w") as output:
        adb = [str(sdk / "platform-tools/adb"), "-s", f"emulator-{port}"]
        emulator = subprocess.Popen([str(sdk / "emulator/emulator"), "-avd", name, "-port", str(port),
                                     "-no-window", "-no-audio", "-no-snapshot", "-gpu", "swiftshader_indirect"],
                                    env=env, stdout=output, stderr=subprocess.STDOUT)
        try:
            wait_for_boot(emulator, adb, name)
            print(f"Testing {key} {version}", flush=True)
            settle_api35_ui = version == "android-35" and (
                page_roundtrip or spread_roundtrip or cloud_browser_only or cloud_offline_sign_out_only or
                shelf_sidebar_only or reading_goals_only or annual_goals_only or home_shortcuts_assets is not None or
                shelf_layout_assets is not None or cold_assets is not None or cloud_account_switch_only or
                catalog_offline_only or shelf_arrival_expiry_only or
                continuous_source_sync_only or chapter_reading_order_only or directory_scroll_only or
                catalog_refresh_position_only or catalog_return_focus_only or catalog_download_actions_only or download_faults_only or
                series_overview_viewport_only or pdf_find_step_only or epub_printed_find_only or
                reader_bookmark_controls_only or large_page_note_only or selection_copy_with_source_only or saved_excerpt_copy_only)
            if (((system_split_assets is not None or talkback_split_focus_only) and key == "tablet35") or
                    settle_api35_ui or
                    ((pdf_selection_note_only or annotation_drafts_only or vertical_reflow_only or vertical_inline_note_only
                      or vertical_finish_only
                      or vertical_authored_scroll_note_only or fixed_epub_geometry_note_only or fixed_epub_selection_note_only
                      or fixed_epub_fragments_only
                      or fixed_svg_viewport_only or fixed_svg_selection_note_only or fixed_svg_vertical_decoration_only
                      or talkback_fixed_note_actions_only)
                     and version == "android-35")):
                # Controller crashes can steal Files and Launcher focus on this headless image.
                # Stop the guest from restarting the controller for background scans during this run.
                ui = AndroidUI(adb)
                ui.shell("settings", "put", "global", "ble_scan_always_enabled", "0")
                ui.shell("cmd", "bluetooth_manager", "disable")
                if re.search(r"mCurrentFocus=[^\n]*Application Error: com\.google\.android\.bluetooth",
                             ui.shell("dumpsys", "window")):
                    ui.shell("input", "keyevent", "KEYCODE_BACK")
            if key == "phone16k":
                page_size = subprocess.check_output([*adb, "shell", "getconf", "PAGE_SIZE"],
                                                    text=True, timeout=10).strip()
                if page_size != "16384":
                    raise RuntimeError(f"Expected 16384-byte runtime pages, got {page_size!r}")
                print(f"Runtime page size {page_size}", flush=True)
            # Check device discovery, split extraction and signing before preparing the old library.
            if split_archive is not None:
                splits = prepare_split_apks(work, sdk, key, adb, bundletool, split_archive)
                if not upgrade_to_splits:
                    install_split_apks(key, adb, splits)
            elif upgrade_to_splits:
                raise RuntimeError("Missing split archive for upgrade")
            # Complete installs before the first accessibility query in these UI checks.
            install_options = ["--no-incremental"] if settle_api35_ui else []
            for apk in signed:
                run(*adb, "install", *install_options, str(apk))
            if settle_api35_ui:
                wait_for_test_launcher(ui, wait_for_fonts=key == "tablet35" and (
                    reader_bookmark_controls_only or large_page_note_only or cloud_browser_only or cloud_offline_sign_out_only))
            debuggable = subprocess.run([*adb, "shell", "run-as", APP, "id"], text=True, capture_output=True)
            if debuggable.returncode == 0 or "package not debuggable" not in debuggable.stdout + debuggable.stderr:
                raise RuntimeError("Installed app did not report the expected non-debuggable Release state")
            if pending_reader_back_only:
                instrument(adb, "-e", "multilingual_reader_mode", "pending-reader-back")
                return
            if annual_goals_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "annual-goals")
                if "PASS: annual-goals 7/4 to 6/4" not in output:
                    raise RuntimeError(f"{key} did not verify the seven-book annual goal")
                return
            if reading_goals_only:
                instrument(adb, "-e", "multilingual_reader_mode", "reading-goals")
                return
            if chapter_reading_order_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "chapter-reading-order")
                for layout in (("SINGLE", "FACING", "CONTINUOUS") if tablet else ("SINGLE", "CONTINUOUS")):
                    if f"PASS: chapter-reading-order {layout}" not in output:
                        raise RuntimeError(f"{key} did not verify chapter order in {layout}")
                return
            if continuous_source_sync_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "continuous-source-sync")
                for fmt in ("TXT", "EPUB"):
                    if f"PASS: continuous-source-sync {fmt}" not in output:
                        raise RuntimeError(f"{key} did not verify the continuous {fmt} anchor")
                return
            if shelf_arrival_expiry_only:
                # Each instrumentation invocation starts a new application process.
                for phase in ("seed", "expire", "reopen"):
                    output = instrument(adb, "-e", "multilingual_reader_mode", f"shelf-arrival-{phase}")
                    if f"PASS: shelf-arrival-{phase}" not in output:
                        raise RuntimeError(f"{key} did not complete the shelf arrival {phase} check")
                return
            if bookmark_relay_port is not None:
                port = f"tcp:{bookmark_relay_port}"
                run(*adb, "reverse", port, port)
                try:
                    output = instrument(adb, "-e", "multilingual_reader_mode", "cloud-bookmark-relay")
                    if "PASS: Android received the iOS Big5 progress resolution without replay" not in output:
                        raise RuntimeError("Missing Android progress resolution result")
                    if "PASS: Android received the iOS deletion and kept the independent note" not in output:
                        raise RuntimeError("Missing Android relay result")
                    if "PASS: Android reviewed its offline edit before updating the replacement iOS bookmark" not in output:
                        raise RuntimeError("Missing Android reverse relay result")
                    if "PASS: Android downloaded the Big5 original, sent progress and retained its local copy" not in output:
                        raise RuntimeError("Missing Android Big5 original relay result")
                    if "PASS: Android restored the damaged Big5 original before sending offline edits" not in output:
                        raise RuntimeError("Missing Android Big5 original repair result")
                    if "PASS: Android sent the vertical EPUB and received the first of two near-identical passages" not in output:
                        raise RuntimeError("Missing Android vertical EPUB relay result")
                    if "PASS: Android read duplicate PDF labels and returned physical page one" not in output:
                        raise RuntimeError("Missing Android PDF relay result")
                finally:
                    subprocess.run([*adb, "reverse", "--remove", port], timeout=10, check=False)
                return
            if cloud_account_switch_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "cloud-account-switch")
                if "PASS: Android offline edits require confirmation against replacement bookmark IDs" not in output:
                    raise RuntimeError(f"{key} did not protect offline edits across a bookmark replacement")
                if "PASS: Android re-added plain and annotated bookmarks use fresh cloud IDs after synced deletions" not in output:
                    raise RuntimeError(f"{key} did not sync re-added bookmarks after completed deletions")
                if "PASS: Android synced verified screen and fixed page percentages without stale layout counts" not in output:
                    raise RuntimeError(f"{key} did not verify cloud reading percentages")
                if "PASS: Android first-sync bookmark names, later rename, private notes and account isolation" not in output:
                    raise RuntimeError(f"{key} did not merge and isolate local and remote bookmark names")
                if "PASS: multilingual cloud anchors Big5, surrogate and vertical EPUB" not in output:
                    raise RuntimeError(f"{key} did not verify legacy text encoding and vertical EPUB cloud positions")
                if "PASS: Android download confirmation, same-title editions, cancel, sign-out and account switch" not in output:
                    raise RuntimeError(f"{key} did not verify account-bound original downloads")
                if "PASS: cloud shelf restored row 11 after recreation and rotation offline, then discarded the old session" not in output:
                    raise RuntimeError(f"{key} did not restore the cloud shelf safely after Activity recreation")
                if "PASS: Android cloud shelf opened the local edition twice" not in output:
                    raise RuntimeError(f"{key} did not verify opening the local edition from its cloud shelf")
                if "PASS: Android shelf row download, remove, reupload, cancellation, foreign edition and stale confirmation" not in output:
                    raise RuntimeError(f"{key} did not verify account-bound cloud shelf transfers")
                if "PASS: Android upload quota, busy transfer and manual retry with local reading data intact" not in output:
                    raise RuntimeError(f"{key} did not verify cloud upload recovery")
                if "PASS: Android read-only cloud shelf" not in output:
                    raise RuntimeError(f"{key} did not verify cloud shelf reading details")
                if "PASS: Android revision-bound removal" not in output:
                    raise RuntimeError(f"{key} did not verify cloud original removal")
                if "PASS: Android conflict locations EPUB" not in output or "PASS: Android bookmark review UI" not in output:
                    raise RuntimeError(f"{key} did not verify native conflict details and choices")
                if "PASS: cloud shelf hides unmeasured TXT and EPUB pages" not in output:
                    raise RuntimeError(f"{key} did not verify shelf progress after cloud sync")
                if "PASS: active reader defers remote progress across process recreation and preserves the prior revision for concurrent edits" not in output:
                    raise RuntimeError(f"{key} did not preserve the active reader's observed cloud revision")
                if "PASS: integrated native cloud shelf kept same-title editions separate and downloaded one confirmed original" not in output:
                    raise RuntimeError(f"{key} did not verify the integrated cloud shelf")
                if "PASS: Android integrated sync queue at 200% dark theme distinguishes mixed RTL editions and filters real catalog tasks" not in output:
                    raise RuntimeError(f"{key} did not verify the accessibility-size sync queue")
                if cloud_shelf_evidence is not None:
                    for name in ("all", "history", "sync-queue", "file-task", "downloaded", "downloaded-list", "large-queue", "large-catalog", "large-history-accepted", "large-history-candidate"):
                        screenshot = subprocess.check_output([*adb, "exec-out", "cat", f"/sdcard/Download/seareader-cloud-shelf-{name}.png"])
                        if not screenshot.startswith(b"\x89PNG\r\n\x1a\n"):
                            raise RuntimeError(f"Missing {key} cloud shelf screenshot: {name}")
                        (cloud_shelf_evidence / f"{key}-{name}.png").write_bytes(screenshot)
                return
            if cloud_offline_sign_out_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "cloud-offline-sign-out")
                if "closed a detached window" not in output:
                    raise RuntimeError(f"{key} did not verify detached account window cleanup")
                if "PASS: Stale device distinguished from unrelated 404 without retry or local sign-out" not in output:
                    raise RuntimeError(f"{key} did not verify stale device handling")
                if "PASS: Same-name device revocation by sign-in time and reference after reordering" not in output:
                    raise RuntimeError(f"{key} did not verify same-name device revocation")
                if "PASS: Device activity time, current row protection and confirmation dismissal" not in output:
                    raise RuntimeError(f"{key} did not verify device activity and revocation dialog cleanup")
                if "PASS: WorkOS chooser reused pending flow and discarded stale requests" not in output:
                    raise RuntimeError(f"{key} did not verify WorkOS browser selection")
                if "PASS: WorkOS accessibility focus on cancel, sign-in and sync" not in output:
                    raise RuntimeError(f"{key} did not verify WorkOS accessibility focus")
                if "PASS: WorkOS start rate limit, service errors, timeout and rejected request before retry" not in output:
                    raise RuntimeError(f"{key} did not verify WorkOS start errors and retry")
                if "PASS: WorkOS expiry while idle, on resume, at reopen and after pending reply, successful redemption retained" not in output:
                    raise RuntimeError(f"{key} did not verify pending WorkOS flow expiry and in-flight success")
                check_reader_anr(adb)
                return
            if cloud_browser_only:
                verify_hosted_workos_browser(adb, use_system_browser=key == "api26",
                                             alternate_browser_apk=alternate_browser_apk)
                return
            if fixed_svg_viewport_only:
                instrument(adb, "-e", "multilingual_reader_mode", "fixed-svg-viewport")
                return
            if fixed_svg_selection_note_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "fixed-svg-selection-note")
                if "FIXED EPUB SELECTION TRANSLATION PASS" not in output:
                    raise RuntimeError(f"{key} did not verify standalone SVG selection translation")
                return
            if fixed_svg_vertical_decoration_only:
                instrument(adb, "-e", "multilingual_reader_mode", "fixed-svg-vertical-decorations")
                return
            if talkback_fixed_note_actions_only:
                enable_talkback(adb)
                instrument(adb, "-e", "multilingual_reader_mode", "talkback-fixed-note-actions")
                return
            if fixed_epub_rotation_only:
                instrument(adb, "-e", "fixed_authored_spreads_only", "true")
                if not tablet:
                    instrument(adb, "-e", "fixed_publication_accessibility_only", "true")
                return
            if series_overview_viewport_only:
                result = instrument(adb, "-e", "multilingual_reader_mode", "series-overview-viewport")
                if "PASS: opened volume 2 and next volume 1.5 from book details" not in result:
                    raise RuntimeError("Book details did not complete the cross-volume navigation checks")
                if "PASS: whitespace-only series search and padded multiword query preserved through reader restart" not in result:
                    raise RuntimeError("Series search did not restore the trimmed query")
                if "PASS: series volume search and anchor" not in result:
                    raise RuntimeError("Series volume grid did not restore its own position and the overview")
                if "PASS: removal of the last volume restored the filtered series overview" not in result:
                    raise RuntimeError("The missing series did not return to the filtered overview")
                return
            if reread_restart_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "reread-restart")
                if "PASS: reread restarted in reader and library with same ID, cancel restored page 2/2" not in output:
                    raise RuntimeError(f"{key} did not verify active reread restart and cancellation")
                return
            if home_resume_cards_only:
                output = instrument(adb, "-e", "home_resume_cards_only", "true")
                if "HOME IMPORT PASS" not in output or "HOME RESUME PASS" not in output:
                    raise RuntimeError(f"{key} did not verify both imported and local resume cards")
                return
            if home_shortcuts_assets is not None:
                verify_home_shortcuts(adb, home_shortcuts_assets, tablet=tablet)
                return
            if epub_printed_find_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "epub-printed-find")
                if "PASS: Android EPUB printed Find" not in output:
                    raise RuntimeError(f"{key} did not verify printed labels and their EPUB destinations")
                if "PASS: Unicode EPUB destinations and PDF whole labels before partial" not in output:
                    raise RuntimeError(f"{key} did not verify multilingual page labels and PDF return")
                check_reader_anr(adb)
                return
            if pdf_find_step_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "pdf-find-step")
                if "PASS: Android PDF adjacent matches" not in output:
                    raise RuntimeError(f"{key} did not complete native PDF search navigation and history")
                if "PASS: PDF reselect preserves visible text and OCR branches" not in output:
                    raise RuntimeError(f"{key} did not verify PDF reselection and zoomed return")
                if not reader_interactions:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if reader_find_continuity_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "reader-find-continuity")
                for layout in ("SINGLE", "CONTINUOUS"):
                    if f"PASS: TXT {layout} Alt released first, history boundary, repeat and cancellation" not in output:
                        raise RuntimeError(f"{key} did not verify Alt release order in {layout}")
                    if f"PASS: TXT {layout} Find interrupted Alt+Page Up without moving" not in output:
                        raise RuntimeError(f"{key} did not verify history cancellation after Find took focus in {layout}")
                for case in ("TXT SINGLE", "TXT CONTINUOUS", "EPUB"):
                    if f"PASS: {case} reselected" not in output:
                        raise RuntimeError(f"{key} did not preserve forward history when reselecting a {case} hit")
                for kind in ("TXT", "EPUB"):
                    if f"PASS: {kind} Find rotated twice" not in output:
                        raise RuntimeError(f"{key} did not retain {kind} search through rotation")
                if not reader_interactions:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if directory_scroll_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "directory-scroll")
                layout = "docked-compact-docked" if key.startswith("tablet") else "compact"
                if f"DIRECTORY SCROLL PASS {layout} selected=32 browsed=" not in output:
                    raise RuntimeError(f"{key} did not verify the long directory in {layout}")
                return
            if reader_bookmark_controls_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "reader-bookmark-controls")
                distinct = set(re.findall(r"^DISTINCT BOOKMARK PASS (\S+) ", output, re.MULTILINE))
                if distinct != {"TXT", "EPUB"}:
                    raise RuntimeError(f"{key} did not distinguish and remove the correct same-page bookmark: {distinct}")
                completed = set(re.findall(r"^READER BOOKMARK PASS (\S+) ", output, re.MULTILINE))
                if completed != {"TXT", "EPUB", "PDF", "v29"}:
                    raise RuntimeError(f"{key} did not verify bookmarks in all three reader formats and v29 migration")
                panels = set(re.findall(r"^READER BOOKMARK PASS (\S+) .* panel=all,filtered note=preserved$", output, re.MULTILINE))
                if panels != {"TXT", "EPUB", "PDF"}:
                    raise RuntimeError(f"{key} did not verify both bookmark panel filters and note retention: {panels}")
                names = re.findall(r"^BOOKMARK NAME PASS (\S+) kept note, owner and position$", output, re.MULTILINE)
                if sorted(names) != ["EPUB", "PDF", "TXT"]:
                    raise RuntimeError(f"{key} did not rename and clear all three bookmarks: {names}")
                deletions = set(re.findall(r"^DELETE NOTE PASS (\S+) kept bookmark and rejected stale edits$", output, re.MULTILINE))
                if deletions != {"TXT", "EPUB", "PDF"}:
                    raise RuntimeError(f"{key} did not verify separate note deletion: {deletions}")
                drafts = set(re.findall(r"^PAGE NOTE PASS (\S+) ", output, re.MULTILINE))
                if drafts != {"retry", "recreate", "stale"}:
                    raise RuntimeError(f"{key} did not verify page note retry, recreation and stale edits: {drafts}")
            if reader_bookmark_controls_only or large_page_note_only:
                ui = AndroidUI(adb)
                if large_page_note_only:
                    ui.shell("settings", "put", "secure", "show_ime_with_hard_keyboard", "1")
                    ui.shell("settings", "put", "system", "font_scale", "2.0")
                    if float(ui.shell("settings", "get", "system", "font_scale")) != 2.0:
                        raise RuntimeError("The emulator did not retain 200% system font scale")
                for kind in ("txt", "epub", "pdf"):
                    def note_snapshot(phase):
                        log = instrument(adb, "-e", "multilingual_reader_mode", f"{phase}-note-{kind}")
                        matches = re.findall(rf"COLD NOTE {kind} ([0-9a-f]{{64}} \d+ (?:\d+|null) \d+)", log)
                        if len(matches) != 1:
                            raise RuntimeError(f"{key} missing {kind} note snapshot after {phase}")
                        return matches[0]
                    original = note_snapshot("large" if large_page_note_only else "seed")
                    ui.shell("am", "force-stop", APP)
                    if note_snapshot("read-large" if large_page_note_only else "read") != original:
                        raise RuntimeError(f"{key} changed the {kind} note anchor or original on cold start")
                    print(f"{key} {kind} cold note search and jump passed", flush=True)
                if large_page_note_only:
                    check_reader_anr(adb)
                if not reader_interactions:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if selected_text_find_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "selected-text-find")
                completed = set(re.findall(r"^SELECTED TEXT FIND PASS (\S+) ", output, re.MULTILINE))
                if completed != {"TXT", "EPUB", "VERTICAL", "PDF"}:
                    raise RuntimeError(f"{key} did not verify all selected text Find formats")
                glossary = set(re.findall(r"^SELECTED GLOSSARY PASS (\S+)$", output, re.MULTILINE))
                if glossary != {"EPUB", "VERTICAL"}:
                    raise RuntimeError(f"{key} did not verify selected glossary definitions in both EPUB layouts")
                if set(re.findall(r"^GLOSSARY SHORTCUT PASS (\S+)$", output, re.MULTILINE)) != {"EPUB", "VERTICAL"}:
                    raise RuntimeError(f"{key} did not verify glossary keyboard navigation in both EPUB layouts")
                if not reader_interactions:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if selection_copy_with_source_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "selection-copy-with-source")
                completed = set(re.findall(r"^COPY WITH SOURCE PASS (\S+) ", output, re.MULTILINE))
                if completed != {"TXT", "EPUB", "VERTICAL", "PDF"}:
                    raise RuntimeError(f"{key} did not verify all selection citation and plain Copy formats")
                if not reader_interactions:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if saved_excerpt_copy_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "saved-excerpt-copy")
                completed = set(re.findall(r"^SAVED EXCERPT PASS (\S+) ", output, re.MULTILINE))
                if completed != {"TXT", "EPUB", "FIXED", "PDF", "PAGE"}:
                    raise RuntimeError(f"{key} did not verify all saved excerpts: {completed}")
                return
            if ocr_find_invalidation_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "ocr-find-invalidation")
                if "PASS: OCR cancellation and unchanged save kept the cached hit" not in output:
                    raise RuntimeError(f"{key} did not verify the OCR search results after editing or clearing text")
                return
            if reflowable_note_retry_only or annotation_drafts_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "reflowable-note-retry")
                for kind, count in (("TXT", 2), ("EPUB", 1)):
                    if f"ANNOTATION DRAFT PASS {kind} existing retry stale segments={count}" not in output:
                        raise RuntimeError(f"{key} did not verify {kind} highlighting drafts after recreation")
                if not annotation_drafts_only:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if selected_text_note_only:
                instrument(adb, "-e", "multilingual_reader_mode", "selected-text-note")
                return
            if fixed_epub_geometry_note_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "fixed-epub-geometry-note")
                if "PASS: fixed EPUB Windows geometry" not in output:
                    raise RuntimeError(f"{key} did not verify the fixed EPUB geometry note")
                return
            if fixed_epub_fragments_only:
                if tablet:
                    # The single-page case pans a tall sheet at 230%, which needs a narrow viewport.
                    ui = AndroidUI(adb)
                    size = re.search(r"Physical size: (\d+)x(\d+)", ui.shell("wm", "size"))
                    if size is None:
                        raise RuntimeError("Could not determine the tablet display size")
                    width, height = map(int, size.groups())
                    ui.shell("wm", "user-rotation", "lock", "1" if width > height else "0")
                output = instrument(adb, "-e", "multilingual_reader_mode", "fixed-epub-fragments")
                if "PASS: fixed EPUB links, contents and printed pages reveal the authored destination" not in output:
                    raise RuntimeError(f"{key} did not verify fixed EPUB fragment positioning")
                for layout in ("SINGLE", "CONTINUOUS"):
                    if not re.search(rf"^FIXED FRAGMENT {layout} glossary page=2 zoom=230% .* focused=true$", output, re.MULTILINE):
                        raise RuntimeError(f"{key} did not reveal the glossary target in {layout}")
                return
            if fixed_epub_selection_note_only:
                pids = []
                for phase in ("live", "cold"):
                    run(*adb, "shell", "am", "force-stop", APP)
                    mode = "fixed-epub-selection-note" if phase == "live" else "fixed-epub-selection-note-cold"
                    output = instrument(adb, "-e", "multilingual_reader_mode", mode)
                    result = re.search(rf"^FIXED EPUB SELECTION NOTE PASS {phase} pid=(\d+)$", output, re.MULTILINE)
                    if result is None:
                        raise RuntimeError(f"{key} did not verify the {phase} fixed EPUB selection note")
                    if phase == "live" and "FIXED EPUB SELECTION TRANSLATION PASS" not in output:
                        raise RuntimeError(f"{key} did not verify XHTML selection translation")
                    pids.append(result[1])
                if pids[0] == pids[1]:
                    raise RuntimeError(f"{key} reused the fixed EPUB reader process")
                run(*adb, "shell", "am", "force-stop", APP)
                verify_fixed_epub_preview_translation(adb, work / "native/android/app/src/androidTest/assets/mobile-fixed-epub.epub")
                return
            if pdf_selection_note_only or annotation_drafts_only:
                pids = []
                for phase, mode in (("live", "pdf-selection-note"), ("cold", "pdf-selection-note-cold")):
                    run(*adb, "shell", "am", "force-stop", APP)
                    output = instrument(adb, "-e", "multilingual_reader_mode", mode)
                    if f"PDF SELECTION NOTE PASS {phase} physicalPage=2" not in output:
                        raise RuntimeError(f"{key} did not verify the {phase} PDF note and its physical page")
                    if phase == "live" and "PDF SELECTION NOTE PASS legacy four styles" not in output:
                        raise RuntimeError(f"{key} did not verify legacy PDF styles")
                    if phase == "live" and "ANNOTATION DRAFT PASS PDF new retry existing style stale bounds=" not in output:
                        raise RuntimeError(f"{key} did not verify PDF annotation drafts after recreation")
                    expected_inline = (("text, margin badge, accessibility action and blank page edges",)
                                       if phase == "live" else
                                       ("cold reopen", "zoomed and panned viewport, virtual accessibility focus and Back",
                                        "continuous scroll position",
                                        "actual facing spread"))
                    if any(f"PDF INLINE NOTE PASS {check}" not in output for check in expected_inline):
                        raise RuntimeError(f"{key} did not verify opening the saved PDF note from the original {phase} reader")
                    pid = re.search(r"^PDF SELECTION NOTE PID (\d+)$", output, re.MULTILINE)
                    if pid is None:
                        raise RuntimeError(f"{key} did not report its {phase} PDF note reader process")
                    pids.append(pid[1])
                if pids[0] == pids[1]:
                    raise RuntimeError(f"{key} reused the PDF note reader process")
                if not annotation_drafts_only:
                    return
                run(*adb, "shell", "pm", "clear", APP)
            if vertical_finish_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "vertical-finish")
                if "restart returned to first column with original round ID" not in output:
                    raise RuntimeError(f"{key} did not verify vertical reread restart")
                if "PASS: vertical EPUB finish" not in output or any(
                        mode not in output for mode in ("manual vertical-rl", "scrolled-continuous vertical-lr", "scrolled-doc vertical-rl")):
                    raise RuntimeError(f"{key} did not verify all vertical EPUB finish boundaries")
                run(*adb, "shell", "am", "force-stop", APP)
                cold = instrument(adb, "-e", "multilingual_reader_mode", "vertical-finish-cold")
                pids = re.findall(r"^VERTICAL FINISH PID (\d+)$", output + "\n" + cold, re.MULTILINE)
                if len(pids) != 2 or pids[0] == pids[1]:
                    raise RuntimeError(f"{key} did not restart the vertical reader process")
                flows = re.findall(r"^VERTICAL FINISH COLD (\S+)$", cold, re.MULTILINE)
                if sorted(flows) != ["manual", "scrolled-continuous", "scrolled-doc"]:
                    raise RuntimeError(f"{key} missing cold vertical finish checks: {flows}")
                return
            if vertical_inline_note_only or vertical_authored_scroll_note_only:
                mode = "vertical-authored-scroll-note" if vertical_authored_scroll_note_only else "vertical-inline-note"
                path = "/vertical-scroll/" if vertical_authored_scroll_note_only else "/vertical-screen/"
                pids = []
                for phase, instrument_mode in (("live", mode), ("cold", f"{mode}-cold")):
                    run(*adb, "shell", "am", "force-stop", APP)
                    output = instrument(adb, "-e", "multilingual_reader_mode", instrument_mode)
                    if not re.search(rf"^VERTICAL INLINE NOTE PASS {phase} .+ path={re.escape(path)}$", output, re.MULTILINE):
                        raise RuntimeError(f"{key} did not verify {phase} vertical original-text notes")
                    if phase == "cold" and vertical_inline_note_only and "VERTICAL INLINE NOTE PASS continuous" not in output:
                        raise RuntimeError(f"{key} did not verify continuous vertical note opening")
                    pid = re.search(r"^VERTICAL INLINE NOTE PID (\d+)$", output, re.MULTILINE)
                    if pid is None:
                        raise RuntimeError(f"{key} did not report its {phase} vertical inline note reader process")
                    pids.append(pid[1])
                if pids[0] == pids[1]:
                    raise RuntimeError(f"{key} reused the original vertical reader process")
                if vertical_inline_note_only:
                    run(*adb, "shell", "am", "force-stop", APP)
                    output = instrument(adb, "-e", "multilingual_reader_mode", "vertical-inline-note-accessibility")
                    if "VERTICAL INLINE NOTE PASS accessibility" not in output:
                        raise RuntimeError(f"{key} did not verify accessibility for vertical source notes")
                return
            if direct_selection_note_only or inline_selection_note_only or annotation_drafts_only:
                selection_mode = "inline-selection-note" if inline_selection_note_only else "direct-selection-note"
                formats = {"TXT", "EPUB", "BIG5", "ARABIC", "CHINESE", "KOREAN"} if inline_selection_note_only else {"TXT", "EPUB", "VERTICAL"}
                pids = []
                for phase, mode in (("live", selection_mode), ("cold", f"{selection_mode}-cold")):
                    run(*adb, "shell", "am", "force-stop", APP)
                    output = instrument(adb, "-e", "multilingual_reader_mode", mode)
                    completed = set(re.findall(rf"^DIRECT SELECTION NOTE PASS {phase} (\S+) ", output, re.MULTILINE))
                    if completed != formats:
                        raise RuntimeError(f"{key} did not verify all {phase} direct selection note formats")
                    if phase == "live":
                        restored = set(re.findall(r"^ANNOTATION DRAFT PASS (\S+) new retry inline=", output, re.MULTILINE))
                        if restored != formats:
                            raise RuntimeError(f"{key} did not verify all selection drafts after recreation: {restored}")
                    if inline_selection_note_only:
                        states = (phase, "continuous") if phase == "cold" else (phase,)
                        for state in states:
                            inline = set(re.findall(rf"^INLINE SELECTION NOTE PASS {state} (\S+)$", output, re.MULTILINE))
                            if inline != formats:
                                raise RuntimeError(f"{key} did not verify {state} inline TXT and horizontal EPUB notes")
                    pid = re.search(r"^DIRECT SELECTION NOTE PID (\d+)$", output, re.MULTILINE)
                    if pid is None:
                        raise RuntimeError(f"{key} did not report its {phase} direct selection note reader process")
                    pids.append(pid[1])
                if pids[0] == pids[1]:
                    raise RuntimeError(f"{key} reused the direct selection note reader process")
                return
            if reflowable_annotation_styles_only:
                pids = []
                for phase, mode in (("live", "reflowable-annotation-styles"),
                                    ("cold", "reflowable-annotation-styles-cold")):
                    run(*adb, "shell", "am", "force-stop", APP)
                    output = instrument(adb, "-e", "multilingual_reader_mode", mode)
                    completed = set(re.findall(rf"^ANNOTATION STYLE PASS {phase} (\S+)$", output, re.MULTILINE))
                    if completed != {"txt", "horizontal", "vertical"}:
                        raise RuntimeError(f"{key} did not verify every {phase} reflowable annotation format")
                    if phase == "live" and "ANNOTATION STYLE PASS migration v28" not in output:
                        raise RuntimeError(f"{key} did not verify the annotation migration")
                    pid = re.search(r"^ANNOTATION STYLE PID (\d+)$", output, re.MULTILINE)
                    if pid is None:
                        raise RuntimeError(f"{key} did not report its {phase} annotation reader process")
                    pids.append(pid[1])
                if pids[0] == pids[1]:
                    raise RuntimeError(f"{key} reused the annotation reader process")
                return
            if vertical_dock_accessibility_diagnostic:
                # Direct WebView inspection keeps an accessibility connection in the app process.
                # Start each attach case in a fresh instrumentation process.
                failed_cases = []
                for attach in ("early", "late", "continuous"):
                    try:
                        instrument(adb, "-e", "multilingual_reader_mode", f"vertical-dock-{attach}")
                    except RuntimeError as error:
                        if str(error) != "Android instrumentation failed":
                            raise
                        failed_cases.append(attach)
                if failed_cases:
                    raise RuntimeError(f"Vertical dock accessibility diagnostic failed in {', '.join(failed_cases)}")
                return
            if manage_shelf_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "manage-shelf")
                if "SHELF MANAGEMENT PASS" not in output:
                    raise RuntimeError(f"{key} did not verify active shelf rename and delete recovery")
                return
            if shelf_batch_actions_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "shelf-batch-actions")
                if not all(marker in output for marker in ("COLLECTION NAME PASS", "COLLECTION ORDER PASS")):
                    raise RuntimeError(f"{key} did not verify duplicate name retry and manual order")
                return
            if import_visibility_only:
                verify_import_visibility(adb, work)
                return
            if mixed_files_import_only or mixed_files_share_only:
                verify_mixed_files_import(adb, work, share=mixed_files_share_only, resize_phone=key == "phone")
                return
            if image_ocr_files_only:
                verify_image_ocr_files(adb, work)
                return
            if pdf_outline_position_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "pdf-outline-position")
                if set(re.findall(r"^PDF OUTLINE PASS (\S+) ", output, re.MULTILINE)) != {"pdf", "azw4"}:
                    raise RuntimeError(f"{key} did not verify both fixed outline formats")
                return
            if translation_only:
                verify_translation_models(adb)
                return
            if shelf_layout_assets is not None:
                if shelf_sidebar_only:
                    verify_shelf_sidebar(adb, shelf_layout_assets)
                elif shelf_favorite_viewport:
                    verify_shelf_favorite_viewport(adb, shelf_layout_assets)
                else:
                    verify_shelf_layout(adb, shelf_layout_assets, tablet=tablet, evidence=shelf_evidence)
                return
            if catalog_assets is not None:
                verify_catalog_downloads(adb, work, catalog_assets)
                return
            if catalog_offline_only:
                verify_catalog_offline(adb)
                return
            if catalog_refresh_position_only:
                verify_catalog_refresh_position(adb)
                return
            if catalog_download_actions_only:
                verify_catalog_download_actions(adb)
                return
            if catalog_return_focus_only:
                verify_catalog_return_focus(adb)
                return
            if download_faults_only:
                port = f"tcp:{download_port}"
                run(*adb, "reverse", port, port)
                output = instrument(adb, "-e", "multilingual_reader_mode", "download-faults",
                                    "-e", "queue_faults", f"http://127.0.0.1:{download_port}")
                if "PASS: interrupted download recovery, empty response retry" not in output:
                    raise RuntimeError(f"{key} did not verify download rejection and retry")
                return
            if epub_system_exchange_only:
                verify_epub_system_exchange(adb, work, epub_exchange_output)
                return
            if system_split_assets is not None:
                verify_system_split(adb, system_split_assets, large_text=split_large_text)
                return
            if epub_link_accessibility_only:
                output = instrument(adb, "-e", "epub_link_accessibility_only", "true")
                if "PASS: accessibility opened an EPUB footnote and jumped to the linked text with return history" not in output:
                    raise RuntimeError(f"{key} did not complete the accessible EPUB link regression")
                return
            if epub_footnote_styles_only:
                output = instrument(adb, "-e", "epub_footnote_styles_only", "true")
                if "PASS: native EPUB footnotes retained inline styles, plain clipboard text and three reader positions" not in output:
                    raise RuntimeError(f"{key} did not verify styled EPUB footnotes")
                return
            if localized_preview_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "localized-preview")
                if "PASS: missing download preview recovered in Simplified Chinese, English, and Japanese" not in output:
                    raise RuntimeError(f"{key} did not verify all three preview error languages")
                return
            if reading_display_only:
                output = instrument(adb, "-e", "reading_display_only", "true")
                if "PASS: reader display default, preference, modal focus and shelf release" not in output:
                    raise RuntimeError(f"{key} did not verify the reader display hold")
                return
            if flow_defaults_only:
                output = instrument(adb, "-e", "epub_default_only", "true")
                if "PASS: imported EPUB and TXT defaults" not in output:
                    raise RuntimeError(f"{key} did not verify imported reading mode defaults")
                return
            if large_txt_import_only:
                verify_large_txt_import(adb, work)
                verify_large_txt_import(adb, work, single_line=True)
                return
            if import_integrity_only:
                output = instrument(adb, "-e", "import_integrity_only", "true")
                if ("PASS: concurrent TXT import and missing-original recovery preserve reading data" not in output
                        or "PASS: first import protected occupied paths and previous bytes on SQL failure" not in output
                        or "PASS: repaired same-length and truncated files" not in output
                        or "PASS: verified originals only, stale preview rejected" not in output):
                    raise RuntimeError(f"{key} did not verify concurrent import and file recovery")
                return
            if authored_epub_direction_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "authored-epub-direction")
                if "PASS: seven authored EPUB paragraph directions in both flowing and mixed books" not in output:
                    raise RuntimeError(f"{key} did not verify authored EPUB paragraph directions")
                return
            if epub_illustration_viewer_only:
                output = instrument(adb, "-e", "multilingual_reader_mode", "epub-illustration-viewer")
                if "PASS: three EPUB illustration inspectors zoomed, panned" not in output:
                    raise RuntimeError(f"{key} did not verify EPUB illustration inspection")
                return
            if measured_txt_only:
                output = instrument(adb, "-e", "measured_txt_only", "true")
                if "PASS: measured paragraph direction across pages for TXT and EPUB" not in output:
                    raise RuntimeError(f"{key} did not verify the direction of split Arabic paragraphs")
                if not re.search(
                    r"^PASS: measured ranges cover TXT and preserve UTF-16 anchors; .*"
                    r"Synthetic 14 MiB: first pages \d+ms, \d+ pages in \d+ms\.$",
                    output, re.MULTILINE,
                ):
                    raise RuntimeError(f"{key} did not verify measured TXT reading and pagination")
                return
            if large_txt_index_only:
                output = instrument(adb, "-e", "large_txt_only", "true")
                samples_tested = re.findall(
                    r"^TXT 14 MiB multiline=(true|false): prefix \d+ ms, stable index \d+ ms$",
                    output, re.MULTILINE,
                )
                if sorted(samples_tested) != ["false", "true"]:
                    raise RuntimeError(f"{key} did not verify both long TXT indexes")
                return
            if vertical_reflow_only:
                for direction in ("rtl", "ltr"):
                    output = instrument(adb, "-e", "measured_vertical_direction", direction)
                    if f"PASS: {direction} measured EPUB" not in output:
                        raise RuntimeError(f"{key} did not verify measured EPUB reflow for {direction}")
                return
            if appearance_only or system_theme_only:
                verify_reader_appearance(adb, cold_assets, system_only=system_theme_only, compact_check=not tablet)
                return
            if talkback_split_focus_only:
                enable_talkback(adb)
                output = instrument(adb, "-e", "multilingual_reader_mode", "talkback-split-focus")
                if "PASS: TalkBack retained Japanese text focus through system split and return" not in output:
                    raise RuntimeError(f"{key} did not verify the split-screen TalkBack focus")
                return
            if theme_accessibility_only or talkback_theme_only or talkback_text_focus_only or talkback_shelf_actions_only:
                mode = "theme-accessibility"
                talkback = talkback_theme_only or talkback_text_focus_only or talkback_shelf_actions_only
                if talkback:
                    ui = enable_talkback(adb)
                    mode = "talkback-text-focus" if talkback_text_focus_only else "talkback-theme"
                if talkback_shelf_actions_only:
                    ui.shell("settings", "put", "system", "font_scale", "2.0")
                    if float(ui.shell("settings", "get", "system", "font_scale")) != 2.0:
                        raise RuntimeError("The emulator did not retain 200% system font scale")
                    output = instrument(adb, "-e", "multilingual_reader_mode", "talkback-shelf-actions")
                    if "PASS: TalkBack focused and activated both shelf actions with matching favorite records" not in output:
                        raise RuntimeError(f"{key} did not verify both shelf actions")
                    return
                output = instrument(adb, "-e", "multilingual_reader_mode", mode)
                files = ("ar-rtl.txt",) if talkback_text_focus_only else ("ar-rtl.txt", "ja-vertical.epub")
                phases = ("light", "dark", "sepia", "sepia-in-light", "follow-restored")
                if talkback_text_focus_only:
                    phases += ("dark", "light-restored") * 2
                expected = [(file, phase) for file in files for phase in phases]
                suffix = " TalkBack-focused" if talkback else ""
                checks = re.findall(rf"^THEME ACCESSIBILITY PASS (\S+) (\S+) paper=\d+/\d+{suffix}$",
                                    output, re.MULTILINE)
                if checks != expected:
                    raise RuntimeError(f"{key} did not verify every continuously connected accessibility phase")
                return
            if cold_assets is not None:
                if large_text:
                    ui = AndroidUI(adb)
                    ui.shell("settings", "put", "system", "font_scale", "2.0")
                    if float(ui.shell("settings", "get", "system", "font_scale")) != 2.0:
                        raise RuntimeError("The emulator did not retain 200% system font scale")
                    print("System font scale 200%", flush=True)
                install_replacement = None
                if upgrade_to_splits:
                    install_replacement = partial(install_split_apks, key, adb, splits, replace=True)
                elif replacement is not None:
                    install_replacement = partial(install_replacement_apk, adb, replacement)
                try:
                    verify_cold_reopen(adb, cold_assets, large_text=large_text, install_replacement=install_replacement,
                                       evidence=reader_evidence,
                                       verify_upgrade_session=verify_upgrade_session,
                                       verify_upgrade_bookmarks=verify_upgrade_bookmarks,
                                       verify_upgrade_annotations=verify_upgrade_annotations,
                                       upgrade_all_languages=upgrade_all_languages,
                                       verify_upgrade_folios=verify_upgrade_folios)
                except Exception:
                    if cold_failure_evidence is not None:
                        capture_cold_failure(adb, cold_failure_evidence, key)
                    raise
                return
            if study_assets is not None:
                verify_study_cards(adb, study_assets, choose_single_page=tablet)
                return
            if cross_page_directory is not None:
                options = ["-e", "cross_page_txt_exchange", "true"]
                if cross_page_return is not None:
                    options.extend(["-e", "cross_page_txt_return",
                                    base64.b64encode(cross_page_return.read_bytes()).decode("ascii")])
                output = instrument(adb, *options)
                if cross_page_return is not None:
                    if ("PASS: iOS round trip restored both segments and one annotation"
                            "; page notes=2, bookmarks=1, repeated import into cleared library" not in output):
                        raise RuntimeError(f"{key} did not verify the iOS selection, page notes and bookmark")
                else:
                    for marker, suffix in (("TXT", "txt"), ("JSON", "json")):
                        match = re.search(rf"^CROSS_PAGE_{marker} ([A-Za-z0-9+/=]+)$", output, re.MULTILINE)
                        if not match:
                            raise RuntimeError(f"{key} did not export {suffix}")
                        (cross_page_directory / f"cross-page-txt-android.{suffix}").write_bytes(
                            base64.b64decode(match[1], validate=True))
                return
            if native_only:
                options = []
                if download_port is not None:
                    port = f"tcp:{download_port}"
                    run(*adb, "reverse", port, port)
                    download_origin = f"http://127.0.0.1:{download_port}"
                    if not wifi_policy:
                        options = ["-e", "queue_fixture", f"{download_origin}/books/harbor-notes.epub",
                                   "-e", "queue_faults", download_origin,
                                   "-e", "resumable_queue_fixture", download_origin]
                if kindlegen_port is not None:
                    port = f"tcp:{kindlegen_port}"
                    run(*adb, "reverse", port, port)
                    options.extend(["-e", "hybrid_fixture",
                                    f"http://127.0.0.1:{kindlegen_port}/sample-multimedia.mobi"])
                if wifi_policy:
                    output = instrument_wifi_policy(adb, options, f"{download_origin}/books/harbor-notes.epub")
                    if "Wi-Fi-only download waits on cellular and resumes on Wi-Fi" not in output:
                        raise RuntimeError(f"{key} did not verify Wi-Fi-only download and retry policy")
                else:
                    output = instrument(adb, *options)
                if "PASS: TXT import, deduplication, reopen" not in output:
                    raise RuntimeError(f"{key} did not complete the native reader suite")
                if download_port is not None and not wifi_policy and "interrupted EPUB resumes at nonzero HTTP range" not in output:
                    raise RuntimeError(f"{key} did not complete the configured download checks")
                return
            mode = ("spread-roundtrip" if spread_roundtrip else "page-roundtrip" if page_roundtrip else "horizontal-selection" if horizontal_selection
                    else "direction" if direction_only else "all")
            if mode == "all" and version in ("android-34", "android-35"):
                wait_for_test_launcher(AndroidUI(adb))
            options = ["-e", "multilingual_reader_mode", mode, "-e", "multilingual_trace_swipe", "true"]
            if direction_only and tablet:
                options.extend(["-e", "multilingual_mixed_facing", "true"])
            output = instrument(adb, *options)
            filenames = re.findall(r"^PASS: (\S+\.(?:txt|epub)) ", output, re.MULTILINE)
            if sorted(filenames) != sorted(samples):
                raise RuntimeError(f"{key} did not pass every sample exactly once")
            if spread_roundtrip:
                rows = re.findall(r"^PASS: (\S+) matched (\d+) pages in (\d+) spreads over (\d+) turns, checked \d+ layout direction marks$",
                                  output, re.MULTILINE)
                if sorted(name for name, pages, spreads, turns in rows
                          if 1 < int(spreads) < int(pages) <= 2 * int(spreads)
                          and int(turns) == 2 * (int(spreads) - 1)
                          and (name == "ja-vertical.epub" or int(spreads) == (int(pages) + 1) // 2)) != sorted(samples):
                    raise RuntimeError(f"{key} did not traverse every spread in both directions")
            if page_roundtrip:
                rows = re.findall(r"^PASS: (\S+) matched (\d+) pages over (\d+) turns, checked \d+ layout direction marks$",
                                  output, re.MULTILINE)
                if sorted(name for name, pages, turns in rows
                          if int(pages) > 1 and int(turns) == 2 * (int(pages) - 1)) != sorted(samples):
                    raise RuntimeError(f"{key} did not traverse every book in both directions")
            if mode == "all":
                for encoding in ("Big5-HKSCS", "EUC-KR", "windows-1256"):
                    if f"PASS: {encoding} selected in Layout and rendered after reopening" not in output:
                        raise RuntimeError(f"{key} did not pass manual {encoding} selection and reopen")
                search = re.findall(r"^PASS: (\S+) .*restored original-script search marking and both return points across rotation(?:, jumped to folio using .+ in progress and find)?$", output, re.MULTILINE)
                if sorted(search) != ["ar-rtl.epub", "ar-rtl.txt", "ja-vertical.epub"]:
                    raise RuntimeError(f"{key} did not pass Japanese and Arabic in-book search and return")
                localized = re.findall(r"^PASS: (\S+) .*jumped to folio using [٠-٩۰-۹]+ in progress and find$", output, re.MULTILINE)
                if sorted(localized) != ["ar-rtl.epub", "ar-rtl.txt"]:
                    raise RuntimeError(f"{key} did not verify Arabic and Persian page digits")
            if direction_only or horizontal_selection:
                selection = re.findall(r"^PASS: (\S+) .*selection dismissed before page turn$", output, re.MULTILINE)
                if sorted(selection) != sorted({name for name in samples if not name.startswith("ja-mixed-")}):
                    raise RuntimeError(f"{key} did not pass selection dismissal on both samples")
                if direction_only:
                    search = re.findall(
                        r"^PASS: (ja-(vertical-(?:lr|rl))-ltr\.epub) .*\2 visible search at \d+:\d+, returned to \d+:\d+, "
                        r"restored original-script search marking and both return points across rotation, "
                        r"selection dismissed before page turn$", output, re.MULTILINE)
                    if sorted(name for name, _ in search) != ["ja-vertical-lr-ltr.epub", "ja-vertical-rl-ltr.epub"]:
                        raise RuntimeError(f"{key} did not preserve both vertical search positions across rotation")
                    if output.count("chapter direction matched both page edges and opposing swipes") != (4 if tablet else 2):
                        raise RuntimeError(f"{key} did not follow the implicit vertical chapter direction")
            if tablet and mode == "all":
                output = instrument(adb, "-e", "fixed_authored_spreads_only", "true")
                if "PASS: authored RTL cover" not in output:
                    raise RuntimeError("Tablet did not pass the fixed-layout RTL spread test")
        except Exception:
            try:
                crash = subprocess.run([*adb, "logcat", "-b", "crash", "-d", "-t", "100"],
                                       capture_output=True, text=True, timeout=5)
                if crash.returncode == 0 and crash.stdout.strip():
                    print(crash.stdout, file=sys.stderr)
                events = subprocess.run([*adb, "logcat", "-b", "events", "-d", "-t", "400"],
                                        capture_output=True, text=True, timeout=5)
                lifecycle = [line for line in events.stdout.splitlines()
                             if APP in line and re.search(r"\bam_(?:anr|crash|kill|proc_died|proc_start)\b", line)]
                if lifecycle:
                    print("\n".join(lifecycle[-12:]), file=sys.stderr)
                if any("am_anr" in line for line in lifecycle) or cloud_browser_only:
                    traces = subprocess.run([*adb, "shell", "dumpsys", "activity", "lastanr-traces"],
                                            capture_output=True, text=True, errors="replace", timeout=15)
                    main = reader_anr_main_thread(traces.stdout)
                    if main:
                        print(main, file=sys.stderr)
            except subprocess.TimeoutExpired:
                pass
            print("\n".join(log.read_text().splitlines()[-15:]), file=sys.stderr)
            raise
        finally:
            if emulator.poll() is None:
                emulator.terminate()
                try:
                    emulator.wait(timeout=20)
                except subprocess.TimeoutExpired:
                    emulator.kill()
                    emulator.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", choices=("both", *PROFILES), default="both")
    packages = parser.add_mutually_exclusive_group()
    packages.add_argument("--apk", type=Path, help="Existing unsigned Release APK built from this source tree")
    packages.add_argument("--bundle", type=Path, help="Existing Release AAB to verify as device-specific APK splits")
    parser.add_argument("--upgrade-from", type=Path,
                        help="Previous unsigned APK for --cold-only in-place upgrade to the current APK or --bundle splits")
    parser.add_argument("--upgrade-all-languages", action="store_true",
                        help="Read all six languages' TXT/EPUB before and after installation")
    parser.add_argument("--verify-upgrade-folios", action="store_true",
                        help="Require unchanged final page or spread and total when pagination should stay identical")
    parser.add_argument("--verify-upgrade-session", action="store_true",
                        help="Check Keystore session retention when both upgrade candidates support WorkOS")
    parser.add_argument("--verify-upgrade-bookmarks", action="store_true",
                        help="Add and reopen each fixture's opening bookmark across an APK upgrade")
    parser.add_argument("--verify-upgrade-annotations", action="store_true",
                        help="Verify colored highlights and unpainted text notes across an APK upgrade")
    parser.add_argument("--bundletool", default="bundletool", help="Bundletool command for split installation")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--study-cards-only", action="store_true", help="Verify vertical and fixed EPUB study cards")
    modes.add_argument("--appearance-only", action="store_true",
                       help="Verify persisted reader paper colors with Arabic TXT and Japanese vertical EPUB")
    modes.add_argument("--system-theme-only", action="store_true",
                       help="Verify live system appearance and independent reader paper with multilingual books")
    modes.add_argument("--theme-accessibility-only", action="store_true",
                       help="Verify the same theme transitions with a continuously connected Android accessibility client")
    modes.add_argument("--vertical-dock-accessibility-diagnostic", action="store_true",
                       help="Compare system and local WebView text nodes through Android 14/15 tablet dock changes")
    modes.add_argument("--large-text-only", action="store_true",
                       help="Verify all 12 system imports and cold reopens at 200%% font size")
    modes.add_argument("--large-txt-index-only", action="store_true",
                       help="Verify initial and complete indexes for two 14 MiB TXT books")
    modes.add_argument("--measured-txt-only", action="store_true",
                       help="Verify TXT pagination and Arabic paragraph direction across TXT/EPUB pages")
    modes.add_argument("--large-txt-import-only", action="store_true",
                       help="Import two 14 MiB TXT samples via Files and verify navigation and cold reopen")
    modes.add_argument("--import-integrity-only", action="store_true",
                       help="Verify concurrent TXT import and repair missing and damaged originals without losing reading data")
    parser.add_argument("--include-api26", action="store_true",
                        help="Add Android 8.0 to import-integrity or EPUB printed Find on both devices with the same APK")
    modes.add_argument("--system-split-only", action="store_true",
                       help="Verify Japanese vertical EPUB, Arabic EPUB/TXT and Big5 TXT in tablet split screen")
    parser.add_argument("--split-large-text", action="store_true",
                        help="Run the tablet split-screen checks at 200%% system text size")
    modes.add_argument("--direction-only", action="store_true", help="Verify explicit and implicit vertical EPUB page direction")
    modes.add_argument("--spread-roundtrip-only", action="store_true",
                       help="Compare both leaves of every tablet spread with source text in all 12 books")
    modes.add_argument("--page-roundtrip-only", action="store_true",
                       help="Compare each rendered single page with source text going forward and back in all 12 books")
    modes.add_argument("--authored-epub-direction-only", action="store_true",
                       help="Verify authored horizontal EPUB paragraph directions, source offsets, and clipboard text")
    modes.add_argument("--vertical-reflow-only", action="store_true",
                       help="Verify vertical EPUB pagination, exact text anchors and window narrowing")
    modes.add_argument("--epub-illustration-viewer-only", action="store_true",
                       help="Verify native illustration inspection and reader position in horizontal and vertical EPUB")
    modes.add_argument("--horizontal-selection-only", action="store_true",
                       help="Verify native selection and page edges in English TXT and Arabic EPUB")
    modes.add_argument("--native-only", action="store_true", help="Run the general native instrumentation suite")
    modes.add_argument("--download-faults-only", action="store_true", help="Verify fault responses and retries with FormatFeed")
    modes.add_argument("--pending-reader-back-only", action="store_true",
                       help="Verify Back cancels async Home and Library opens on Android 8 and 15")
    modes.add_argument("--annual-goals-only", action="store_true",
                       help="Check the annual list, progress cap and a prior-year finish date on seven books")
    modes.add_argument("--reading-goals-only", action="store_true",
                       help="Verify the native reading goals, calendar and streak display")
    modes.add_argument("--chapter-reading-order-only", action="store_true",
                       help="Check numbered EPUB lines across a short middle chapter in paged and continuous layouts")
    modes.add_argument("--continuous-source-sync-only", action="store_true",
                       help="Check continuous TXT and EPUB scroll position, bookmarks and cloud anchors")
    modes.add_argument("--cloud-bookmark-relay", type=Path, help="Temporary session from verify_mobile_bookmark_relay.py")
    modes.add_argument("--cloud-account-switch-only", action="store_true",
                       help="Verify account-owned originals, progress and bookmarks across a native Android account switch")
    modes.add_argument("--cloud-offline-sign-out-only", action="store_true",
                       help="Verify Android session recovery, offline sign-out and device revocation")
    modes.add_argument("--fixed-svg-viewport-only", action="store_true",
                       help="Verify standalone fixed EPUB SVG viewport, annotation geometry and authored links")
    modes.add_argument("--fixed-svg-selection-note-only", action="store_true",
                       help="Verify standalone fixed EPUB SVG text selection, Copy, note creation and source reopening")
    modes.add_argument("--fixed-svg-vertical-decoration-only", action="store_true",
                       help="Verify SVG vertical annotation edges, horizontal fallback and portable geometry")
    modes.add_argument("--talkback-fixed-note-actions-only", action="store_true",
                       help="Verify TalkBack focus and separate actions for fixed EPUB notes with the same quotation")
    modes.add_argument("--reading-display-only", action="store_true", help="Verify the reader display hold and release")
    modes.add_argument("--reread-restart-only", action="store_true",
                       help="Restart the current round in the reader and library and restore the pre-round page")
    modes.add_argument("--home-resume-cards-only", action="store_true",
                       help="Verify the three home resume cards, overflow and keyboard focus on return")
    modes.add_argument("--home-shortcuts-only", action="store_true",
                       help="Verify native Home actions in three languages at standard and large text sizes")
    modes.add_argument("--flow-defaults-only", action="store_true", help="Verify imported EPUB and TXT reading mode defaults")
    modes.add_argument("--epub-system-exchange-only", action="store_true",
                       help="Use Files to verify EPUB data import, cancel, malformed input rejection and cold reopen")
    modes.add_argument("--cross-page-txt-exchange-dir", type=Path,
                       help="Write cross-page TXT exchange fixtures from a single Android device profile")
    modes.add_argument("--cold-only", action="store_true", help="Import every fixture through Files and verify cold reopen")
    modes.add_argument("--catalog-download-formats-only", action="store_true",
                       help="Verify RSS and OPDS catalog encodings, downloads and cold reopen")
    modes.add_argument("--catalog-refresh-position-only", action="store_true",
                       help="Verify refresh preserves the visible Android OPDS row after inserting new entries")
    modes.add_argument("--catalog-offline-only", action="store_true",
                       help="Verify offline cold reopen, refresh recovery and removal of an OPDS subscription")
    modes.add_argument("--catalog-download-actions-only", action="store_true",
                       help="Verify OPDS and RSS download-and-preview/import, cancellation, cold return and retries")
    modes.add_argument("--catalog-return-focus-only", action="store_true",
                       help="Verify that OPDS Back restores the exact source control and scroll position")
    modes.add_argument("--mixed-files-import-only", action="store_true",
                       help="Verify mixed system Files import, duplicate rejection and original hashes")
    modes.add_argument("--mixed-files-share-only", action="store_true",
                       help="Verify mixed attachments sent through the system Files share sheet")
    modes.add_argument("--import-visibility-only", action="store_true",
                       help="Verify that a new book is visible at the end of a manually ordered list after import and reading")
    modes.add_argument("--image-ocr-files-only", action="store_true",
                       help="Verify system Files OCR, clipboard readback and blank/damaged image handling")
    modes.add_argument("--pdf-outline-position-only", action="store_true",
                       help="Verify same-page PDF and AZW4 outline destinations and viewport return")
    modes.add_argument("--translation-only", action="store_true",
                       help="Download Chinese and Japanese models and verify cold offline translation")
    modes.add_argument("--talkback-theme-only", action="store_true",
                       help="Verify TalkBack can focus reader text across paper and system theme changes")
    modes.add_argument("--talkback-split-focus-only", action="store_true",
                       help="Verify the Japanese text focus through real Android 15 tablet split screen")
    modes.add_argument("--talkback-text-focus-only", action="store_true",
                       help="Verify automatic TalkBack focus restoration in native TXT after a system theme change")
    modes.add_argument("--talkback-shelf-actions-only", action="store_true",
                       help="Verify TalkBack focus and activation on the list book action buttons at 200%% text size")
    modes.add_argument("--epub-link-accessibility-only", action="store_true",
                       help="Verify accessible EPUB footnotes, links, return history, and rendered highlights")
    modes.add_argument("--epub-footnote-styles-only", action="store_true",
                       help="Verify native EPUB footnote styles, plain clipboard text and horizontal, vertical, and fixed reader positions")
    modes.add_argument("--localized-preview-only", action="store_true",
                       help="Verify recovery and localized alerts for a missing downloaded preview")
    modes.add_argument("--shelf-layout-only", action="store_true",
                       help="Verify the three library themes at standard and 200%% system text size")
    modes.add_argument("--shelf-sidebar-only", action="store_true",
                       help="Verify tablet sidebar visibility across filters, cold restarts, resize and reading")
    modes.add_argument("--shelf-favorite-viewport-only", action="store_true",
                       help="Verify that adding and removing a favorite preserves a scrolled book list")
    modes.add_argument("--series-overview-viewport-only", action="store_true",
                       help="Verify book details, next volume and return to a scrolled, filtered series overview")
    modes.add_argument("--manage-shelf-only", action="store_true",
                       help="Verify the shelf viewport, rename, deletion rollback and retry")
    modes.add_argument("--shelf-batch-actions-only", action="store_true",
                       help="Verify native grid and list selection, batch favorites and custom bookshelf membership")
    modes.add_argument("--shelf-arrival-expiry-only", action="store_true",
                       help="Verify manual order and the 24-hour home badge across idle expiry and cold launches")
    modes.add_argument("--reader-interactions-only", action="store_true",
                       help="Verify Find, bookmarks, selected-text Find, copy with source and saved excerpts in one build")
    modes.add_argument("--reader-find-continuity-only", action="store_true",
                       help="Verify in-book query and selected result batch survive reopening Find")
    modes.add_argument("--epub-printed-find-only", action="store_true",
                       help="Check EPUB printed labels, text, numeric page suggestions and return history")
    modes.add_argument("--pdf-find-step-only", action="store_true",
                       help="Check native PDF match rectangles, batch navigation, OCR pages and return history")
    modes.add_argument("--directory-scroll-only", action="store_true",
                       help="Verify current and browsed chapters in a long compact or docked native directory")
    modes.add_argument("--large-page-note-only", action="store_true",
                       help="Save page notes with the software keyboard at 200%% text size and verify cold reopen")
    modes.add_argument("--reader-bookmark-controls-only", action="store_true",
                       help="Verify native bookmarks and page-note drafts across write failure, recreation and concurrent changes")
    modes.add_argument("--selected-text-find-only", action="store_true",
                       help="Verify literal native selected-text Find and exact return for text, EPUB and PDF")
    modes.add_argument("--selection-copy-with-source-only", action="store_true",
                       help="Verify exact citation and plain copy from native TXT, EPUB and PDF selections")
    modes.add_argument("--saved-excerpt-copy-only", action="store_true",
                       help="Read back saved text, fixed EPUB, PDF and page notes copied from native annotation menus")
    modes.add_argument("--ocr-find-invalidation-only", action="store_true",
                       help="Verify clearing or replacing saved OCR invalidates cached results without losing the query")
    modes.add_argument("--reflowable-note-retry-only", action="store_true",
                       help="Verify a rejected TXT or EPUB annotation note save keeps its draft for retry")
    modes.add_argument("--annotation-drafts-only", action="store_true",
                       help="Verify TXT, EPUB and PDF selection and highlight drafts across activity recreation")
    modes.add_argument("--reflowable-annotation-styles-only", action="store_true",
                       help="Verify reflowable annotation styles, v28 migration, export, and cold reader reopening")
    modes.add_argument("--selected-text-note-only", action="store_true",
                       help="Verify exact selected-text notes round-trip and survive clearing highlight paint")
    modes.add_argument("--direct-selection-note-only", action="store_true",
                       help="Verify direct TXT and EPUB selection notes, cancel, save retry, export and cold reopen")
    modes.add_argument("--inline-selection-note-only", action="store_true",
                       help="Verify horizontal TXT and EPUB notes open from the original text in paged and continuous reading")
    modes.add_argument("--vertical-inline-note-only", action="store_true",
                       help="Verify original vertical EPUB note taps, exact note edits and authored link precedence")
    modes.add_argument("--vertical-finish-only", action="store_true",
                       help="Verify native finish controls at the visible end of joined and chapter-scrolled EPUB columns")
    modes.add_argument("--vertical-authored-scroll-note-only", action="store_true",
                       help="Verify original vertical EPUB notes in the book's authored scrolling layout")
    modes.add_argument("--pdf-selection-note-only", action="store_true",
                       help="Verify native PDF selection notes, exact geometry, paint, Windows v1 exchange and cold reopen")
    modes.add_argument("--fixed-epub-geometry-note-only", action="store_true",
                       help="Verify imported Windows fixed EPUB notes, original page geometry, editing and export")
    modes.add_argument("--fixed-epub-fragments-only", action="store_true",
                       help="Verify fixed EPUB authored links and printed page fragments at a zoomed viewport")
    modes.add_argument("--fixed-epub-rotation-only", action="store_true",
                       help="Verify authored RTL spread rotation, and zoomed viewport rotation on phones")
    modes.add_argument("--fixed-epub-selection-note-only", action="store_true",
                       help="Verify native fixed EPUB selection and translation, cold note opening and author links")
    parser.add_argument("--cloud-shelf-evidence-dir", type=Path, help="Keep synthetic integrated cloud shelf screenshots")
    parser.add_argument("--shelf-evidence-dir", type=Path, help="Write native bookshelf screenshots to a new directory")
    parser.add_argument("--reader-evidence-dir", type=Path,
                        help="Capture opening and cold-restored pages under SEAREADER_SCRATCH")
    parser.add_argument("--cold-failure-evidence-dir", type=Path,
                        help="Keep a screenshot and the last accessibility dump only if a cold reopen check fails")
    parser.add_argument("--download-fixture-port", type=int, help="Host port of the local fault-enabled FormatFeed server")
    parser.add_argument("--wifi-download-policy", action="store_true",
                        help="Switch the isolated Android 14/15 emulator from cellular to Wi-Fi during download tests")
    parser.add_argument("--cross-page-txt-return", type=Path, help="Verify a TXT annotation re-exported by iOS")
    parser.add_argument("--epub-exchange-output", type=Path,
                        help="Stage the system EPUB exchange export for Apple in the shared scratch directory")
    parser.add_argument("--kindlegen-fixture-port", type=int, help="Host port serving the pinned sample-multimedia.mobi")
    modes.add_argument("--cloud-browser-only", action="store_true",
                       help="Exercise a real WorkOS browser launch failure, retry and cancellation")
    parser.add_argument("--dual-browser", action="store_true",
                        help="Build an isolated test-only WebView activity for the dual-browser chooser test")
    args = parser.parse_args()
    if args.spread_roundtrip_only and args.device not in {"tablet", "tablet35"}:
        parser.error("--spread-roundtrip-only requires --device tablet or tablet35")
    if args.dual_browser and (not args.cloud_browser_only or args.device not in {"phone", "tablet35"}):
        parser.error("--dual-browser requires --cloud-browser-only and --device phone or tablet35")
    if args.reader_interactions_only:
        args.pdf_find_step_only = True
        args.reader_find_continuity_only = True
        args.reader_bookmark_controls_only = True
        args.selected_text_find_only = True
        args.selection_copy_with_source_only = True
        args.saved_excerpt_copy_only = True
    if args.cloud_browser_only and args.device not in {"phone", "tablet35", "api26"}:
        parser.error("--cloud-browser-only requires --device phone, tablet35, or api26")
    if args.epub_exchange_output is not None:
        args.epub_exchange_output = args.epub_exchange_output.resolve()
        if not args.epub_system_exchange_only or args.device == "both":
            parser.error("--epub-exchange-output requires --epub-system-exchange-only and one device")
        if not args.epub_exchange_output.is_relative_to(Path(os.environ["SEAREADER_SCRATCH"]).resolve()):
            parser.error("--epub-exchange-output must be in SEAREADER_SCRATCH")
        if args.epub_exchange_output.exists():
            parser.error("--epub-exchange-output must be a new file")
    if args.reader_evidence_dir is not None:
        if not (args.cold_only or args.large_text_only) or args.upgrade_from:
            parser.error("--reader-evidence-dir requires --cold-only or --large-text-only without an upgrade")
        root = args.reader_evidence_dir.resolve()
        if root.exists() or not root.is_relative_to(Path(os.environ["SEAREADER_SCRATCH"]).resolve()):
            parser.error("--reader-evidence-dir must be a new directory in SEAREADER_SCRATCH")
    if args.cold_failure_evidence_dir is not None and not (args.cold_only or args.large_text_only):
        parser.error("--cold-failure-evidence-dir requires --cold-only or --large-text-only")
    if args.cloud_shelf_evidence_dir is not None and (not args.cloud_account_switch_only or args.cloud_shelf_evidence_dir.exists()):
        parser.error("--cloud-shelf-evidence-dir requires --cloud-account-switch-only and a new directory")
    if args.shelf_evidence_dir is not None and (not args.shelf_layout_only or args.device not in ("phone", "tablet", "tablet35", "both")):
        parser.error("--shelf-evidence-dir requires --shelf-layout-only and a phone or tablet profile")
    if args.shelf_sidebar_only and args.device not in ("tablet", "tablet35"):
        parser.error("--shelf-sidebar-only requires --device tablet or tablet35")
    if args.bundle and shutil.which(args.bundletool) is None:
        parser.error(f"--bundle requires bundletool; cannot run {args.bundletool!r}. "
                     "Add it to PATH or pass an executable with --bundletool.")
    if args.system_split_only and args.device not in ("both", "tablet", "tablet35"):
        parser.error("--system-split-only requires a tablet profile")
    if args.split_large_text and not args.system_split_only:
        parser.error("--split-large-text requires --system-split-only")
    if args.talkback_split_focus_only and args.device != "tablet35":
        parser.error("--talkback-split-focus-only requires --device tablet35")
    if args.vertical_dock_accessibility_diagnostic and args.device not in ("tablet", "tablet35"):
        parser.error("--vertical-dock-accessibility-diagnostic requires --device tablet or tablet35")
    if args.wifi_download_policy and (not args.native_only or args.download_fixture_port is None
                                      or args.device == "api26"):
        parser.error("--wifi-download-policy requires --native-only, --download-fixture-port and an Android 14/15 profile")
    if args.upgrade_from and not args.cold_only:
        parser.error("--upgrade-from requires --cold-only")
    if args.verify_upgrade_session and not args.upgrade_from:
        parser.error("--verify-upgrade-session requires --upgrade-from")
    if args.verify_upgrade_bookmarks and not args.upgrade_from:
        parser.error("--verify-upgrade-bookmarks requires --upgrade-from")
    if args.verify_upgrade_annotations and not args.upgrade_from:
        parser.error("--verify-upgrade-annotations requires --upgrade-from")
    if args.upgrade_all_languages and not args.upgrade_from:
        parser.error("--upgrade-all-languages requires --upgrade-from")
    if args.verify_upgrade_folios and not args.upgrade_from:
        parser.error("--verify-upgrade-folios requires --upgrade-from")
    if args.kindlegen_fixture_port is not None:
        if not args.native_only:
            parser.error("--kindlegen-fixture-port requires --native-only")
        if not 1 <= args.kindlegen_fixture_port <= 65535:
            parser.error("--kindlegen-fixture-port must be between 1 and 65535")
    if args.cross_page_txt_return and not args.cross_page_txt_exchange_dir:
        parser.error("--cross-page-txt-return requires --cross-page-txt-exchange-dir")
    if args.cross_page_txt_exchange_dir:
        if args.device == "both":
            parser.error("--cross-page-txt-exchange-dir requires one device profile")
    if args.download_fixture_port is not None:
        if not (args.native_only or args.download_faults_only):
            parser.error("--download-fixture-port requires --native-only or --download-faults-only")
        if not 1 <= args.download_fixture_port <= 65535:
            parser.error("--download-fixture-port must be between 1 and 65535")
        try:
            with socket.create_connection(("127.0.0.1", args.download_fixture_port), timeout=3):
                pass
        except OSError as error:
            parser.error(f"Download fixture server is unavailable on 127.0.0.1:{args.download_fixture_port} ({error}). "
                         "Start the source fixture server documented in README.md.")
    elif args.download_faults_only:
        parser.error("--download-faults-only requires --download-fixture-port")
    default_sdk = Path.home() / ("Library/Android/sdk" if sys.platform == "darwin" else "Android/Sdk")
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or default_sdk).expanduser().resolve()
    selection = ("phone", "tablet") if args.device == "both" else [args.device]
    if args.include_api26:
        if not (args.import_integrity_only or args.epub_printed_find_only) or args.device != "both":
            parser.error("--include-api26 requires --device both with --import-integrity-only or --epub-printed-find-only")
        selection = ("api26", "phone", "tablet")
    if args.annotation_drafts_only and args.device == "both":
        selection = ("phone", "tablet35")
    if args.home_shortcuts_only and args.device == "both":
        selection = ("phone", "tablet35")
    if args.home_shortcuts_only and args.device == "api26":
        parser.error("--home-shortcuts-only requires per-app locales on Android 13 or newer")
    if args.fixed_svg_selection_note_only and args.device == "both":
        selection = ("tablet", "phone")
    if args.system_split_only and args.device == "both":
        selection = ["tablet"]
    if args.pending_reader_back_only and args.device == "both":
        selection = ["api26", "phone"]
    if args.epub_footnote_styles_only and args.device == "api26":
        parser.error("--epub-footnote-styles-only needs Android 14 or 15 window inspection")

    for device in selection:
        package = system_image_package(device)
        image = sdk.joinpath(*package.split(";"))
        if not (image / "system.img").is_file():
            parser.error(f"Missing Android system image for {device}: {package} in {sdk}")
    if args.cross_page_txt_exchange_dir:
        args.cross_page_txt_exchange_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="seareader-android-multilingual-") as scratch:
        work = Path(scratch).resolve()
        avds = work / "avd"
        avds.mkdir()
        emulator_home = work / "emulator-home"
        emulator_home.mkdir()
        env = dict(os.environ, ANDROID_HOME=str(sdk), ANDROID_SDK_ROOT=str(sdk),
                   ANDROID_AVD_HOME=str(avds), ANDROID_EMULATOR_HOME=str(emulator_home))
        android, samples = prepare_project(work, direction_variants=args.direction_only)
        relay_port = None
        if args.cloud_bookmark_relay:
            relay = args.cloud_bookmark_relay.resolve(strict=True)
            if not relay.is_relative_to(Path(os.environ["SEAREADER_SCRATCH"]).resolve()):
                parser.error("The relay configuration must be in SEAREADER_SCRATCH")
            relay_port = int(json.loads(relay.read_text())["port"])
            shutil.copyfile(relay, android / "app/src/androidTest/assets/bookmark-relay.json")
        if args.directory_scroll_only:
            from verify_apple_multilingual import directory_scroll_fixture
            directory_scroll_fixture(android / "app/src/androidTest/assets/multilingual")
        if args.chapter_reading_order_only:
            from FormatFeed.printed_find_fixtures import write_continuous_source_fixtures
            write_continuous_source_fixtures(android / "app/src/androidTest/assets/multilingual")
        if args.epub_printed_find_only:
            from FormatFeed.printed_find_fixtures import write_printed_find_fixtures
            write_printed_find_fixtures(android / "app/src/androidTest/assets/multilingual")
        if len(samples) != (16 if args.direction_only else 12):
            raise RuntimeError("Unexpected number of multilingual sample files")
        if args.direction_only:
            samples = {name for name in samples if name.endswith("-ltr.epub") or name.startswith("ja-mixed-")}
        if args.horizontal_selection_only:
            samples = {"en.txt", "ar-rtl.epub"}
        study_assets = None
        if (args.study_cards_only or args.native_only or args.flow_defaults_only or args.vertical_reflow_only
                or args.reader_bookmark_controls_only or args.large_page_note_only or args.home_resume_cards_only or args.reread_restart_only or args.reader_find_continuity_only
                or args.cloud_account_switch_only or args.cloud_bookmark_relay or args.saved_excerpt_copy_only
                or (args.shelf_layout_only and args.shelf_evidence_dir is not None)
                or args.catalog_download_formats_only or args.epub_link_accessibility_only or args.epub_footnote_styles_only
                or args.pdf_outline_position_only
                or args.authored_epub_direction_only or args.epub_illustration_viewer_only
                or args.fixed_epub_geometry_note_only or args.fixed_epub_selection_note_only
                or args.fixed_epub_fragments_only or args.fixed_epub_rotation_only):
            generator = ROOT / "native/tests/FormatFeed/mobile_fixtures.py"
            run(sys.executable, "-B", str(generator), "--native-root", str(work / "native"))
            if args.study_cards_only:
                study_assets = android / "app/src/androidTest/assets"
        if args.flow_defaults_only or args.native_only:
            fixture = ROOT / "native/tests/FormatFeed/epub-exchange/epub-default-from-ios.json"
            shutil.copy2(fixture, android / "app/src/androidTest/assets" / fixture.name)
        ui_only = (args.system_split_only or args.catalog_download_formats_only or args.large_text_only or args.shelf_layout_only
                   or args.cloud_browser_only or args.shelf_sidebar_only or args.appearance_only
                   or args.shelf_favorite_viewport_only or (args.cold_only and args.upgrade_from is None))
        tasks = [] if ui_only else [":app:assembleReleaseAndroidTest"]
        if args.apk is None and args.bundle is None:
            tasks.append(":app:assembleRelease")
        if tasks:
            run(str(android / "gradlew"), "--no-daemon", "--console=plain", "-Pkotlin.compiler.execution.strategy=in-process",
                "-PseaReaderTestBuildType=release",
                *tasks, cwd=android, env=env)
        output = android / "app/build/outputs/apk"
        bundle = args.bundle.resolve(strict=True) if args.bundle else None
        candidate = None if bundle else (args.apk.resolve(strict=True) if args.apk else
                                         output / "release/app-release-unsigned.apk")
        runner = None
        if not ui_only:
            runner, = (output / "androidTest").rglob("*.apk")
        previous = args.upgrade_from.resolve(strict=True) if args.upgrade_from else None
        signed, archive = sign_apks(work, sdk, candidate, runner, bundle, args.bundletool, previous_apk=previous)
        alternate_browser_apk = build_test_browser(work, sdk) if args.dual_browser else None
        # The signed copies live at the scratch root. Release Gradle intermediates
        # before the emulator checks available space for its userdata partition.
        if tasks:
            shutil.rmtree(android / "app/build")
        replacement = None
        if previous is not None:
            if archive is None:
                replacement, runner_apk, previous_apk = signed
            else:
                runner_apk, previous_apk = signed
            signed = [previous_apk, runner_apk]
        if args.shelf_evidence_dir is not None:
            args.shelf_evidence_dir.mkdir(parents=True)
        if args.cloud_shelf_evidence_dir is not None:
            args.cloud_shelf_evidence_dir.mkdir(parents=True)
        for device in selection:
            reader_evidence = None
            if args.reader_evidence_dir is not None:
                reader_evidence = args.reader_evidence_dir / device
                reader_evidence.mkdir(parents=True)
            cold_assets = (android / "app/src/androidTest/assets/multilingual"
                           if args.cold_only or args.large_text_only or args.appearance_only or args.system_theme_only
                           else None)
            verify_profile(work, sdk, device, env, signed, samples, cold_assets, study_assets,
                               pdf_outline_position_only=args.pdf_outline_position_only,
                               large_text=args.large_text_only, appearance_only=args.appearance_only,
                               theme_accessibility_only=args.theme_accessibility_only,
                               talkback_split_focus_only=args.talkback_split_focus_only,
                           system_theme_only=args.system_theme_only, direction_only=args.direction_only,
                           page_roundtrip=args.page_roundtrip_only, spread_roundtrip=args.spread_roundtrip_only,
                           horizontal_selection=args.horizontal_selection_only, vertical_reflow_only=args.vertical_reflow_only,
                               epub_illustration_viewer_only=args.epub_illustration_viewer_only,
                           large_txt_index_only=args.large_txt_index_only, measured_txt_only=args.measured_txt_only,
                           authored_epub_direction_only=args.authored_epub_direction_only,
                           large_txt_import_only=args.large_txt_import_only,
                           import_integrity_only=args.import_integrity_only,
                           system_split_assets=(android / "app/src/androidTest/assets/multilingual"
                                                if args.system_split_only else None),
                           split_large_text=args.split_large_text,
                           replacement=replacement,
                           split_archive=archive, upgrade_to_splits=previous is not None and archive is not None,
                           verify_upgrade_session=args.verify_upgrade_session,
                           verify_upgrade_bookmarks=args.verify_upgrade_bookmarks,
                           verify_upgrade_annotations=args.verify_upgrade_annotations,
                           upgrade_all_languages=args.upgrade_all_languages,
                           verify_upgrade_folios=args.verify_upgrade_folios,
                           bundletool=args.bundletool, native_only=args.native_only,
                           reading_display_only=args.reading_display_only,
                           flow_defaults_only=args.flow_defaults_only,
                           download_port=args.download_fixture_port,
                           cross_page_directory=args.cross_page_txt_exchange_dir,
                           cross_page_return=args.cross_page_txt_return,
                           kindlegen_port=args.kindlegen_fixture_port,
                           epub_system_exchange_only=args.epub_system_exchange_only,
                           epub_exchange_output=args.epub_exchange_output,
                           catalog_assets=(android / "app/src/androidTest/assets"
                                           if args.catalog_download_formats_only else None),
                           wifi_policy=args.wifi_download_policy,
                           image_ocr_files_only=args.image_ocr_files_only,
                           mixed_files_import_only=args.mixed_files_import_only,
                           mixed_files_share_only=args.mixed_files_share_only,
                           import_visibility_only=args.import_visibility_only,
                           translation_only=args.translation_only,
                           talkback_theme_only=args.talkback_theme_only,
                           talkback_text_focus_only=args.talkback_text_focus_only,
                           talkback_shelf_actions_only=args.talkback_shelf_actions_only,
                           shelf_sidebar_only=args.shelf_sidebar_only,
                           shelf_layout_assets=(android / "app/src/androidTest/assets/multilingual"
                                                if args.shelf_layout_only or args.shelf_favorite_viewport_only or args.shelf_sidebar_only
                                                else None),
                           shelf_evidence=args.shelf_evidence_dir,
                           shelf_favorite_viewport=args.shelf_favorite_viewport_only,
                           home_resume_cards_only=args.home_resume_cards_only, reread_restart_only=args.reread_restart_only,
                           home_shortcuts_assets=(android / "app/src/androidTest/assets/multilingual"
                                                  if args.home_shortcuts_only else None),
                           epub_link_accessibility_only=args.epub_link_accessibility_only,
                           epub_footnote_styles_only=args.epub_footnote_styles_only,
                           localized_preview_only=args.localized_preview_only,
                           cold_failure_evidence=args.cold_failure_evidence_dir,
                           reader_evidence=reader_evidence,
                           pending_reader_back_only=args.pending_reader_back_only,
                           cloud_account_switch_only=args.cloud_account_switch_only, cloud_shelf_evidence=args.cloud_shelf_evidence_dir,
                           bookmark_relay_port=relay_port,
                           reading_goals_only=args.reading_goals_only, annual_goals_only=args.annual_goals_only,
                           cloud_offline_sign_out_only=args.cloud_offline_sign_out_only,
                           cloud_browser_only=args.cloud_browser_only,
                           alternate_browser_apk=alternate_browser_apk,
                           fixed_svg_viewport_only=args.fixed_svg_viewport_only,
                           fixed_svg_selection_note_only=args.fixed_svg_selection_note_only,
                           fixed_svg_vertical_decoration_only=args.fixed_svg_vertical_decoration_only,
                           talkback_fixed_note_actions_only=args.talkback_fixed_note_actions_only,
                           catalog_refresh_position_only=args.catalog_refresh_position_only,
                           catalog_offline_only=args.catalog_offline_only,
                           catalog_download_actions_only=args.catalog_download_actions_only,
                           catalog_return_focus_only=args.catalog_return_focus_only,
                           download_faults_only=args.download_faults_only,
                           series_overview_viewport_only=args.series_overview_viewport_only,
                           manage_shelf_only=args.manage_shelf_only,
                           shelf_batch_actions_only=args.shelf_batch_actions_only,
                           shelf_arrival_expiry_only=args.shelf_arrival_expiry_only,
                           continuous_source_sync_only=args.continuous_source_sync_only,
                           chapter_reading_order_only=args.chapter_reading_order_only,
                           reader_interactions=args.reader_interactions_only,
                           reader_find_continuity_only=args.reader_find_continuity_only,
                           pdf_find_step_only=args.pdf_find_step_only,
                           epub_printed_find_only=args.epub_printed_find_only,
                           directory_scroll_only=args.directory_scroll_only,
                           reader_bookmark_controls_only=args.reader_bookmark_controls_only,
                           large_page_note_only=args.large_page_note_only,
                           selected_text_find_only=args.selected_text_find_only,
                           selection_copy_with_source_only=args.selection_copy_with_source_only,
                           saved_excerpt_copy_only=args.saved_excerpt_copy_only,
                           ocr_find_invalidation_only=args.ocr_find_invalidation_only,
                           reflowable_note_retry_only=args.reflowable_note_retry_only,
                           annotation_drafts_only=args.annotation_drafts_only,
                           reflowable_annotation_styles_only=args.reflowable_annotation_styles_only,
                           selected_text_note_only=args.selected_text_note_only,
                           direct_selection_note_only=args.direct_selection_note_only,
                           inline_selection_note_only=args.inline_selection_note_only,
                           vertical_inline_note_only=args.vertical_inline_note_only,
                           vertical_finish_only=args.vertical_finish_only,
                           vertical_authored_scroll_note_only=args.vertical_authored_scroll_note_only,
                           pdf_selection_note_only=args.pdf_selection_note_only,
                           fixed_epub_geometry_note_only=args.fixed_epub_geometry_note_only,
                           fixed_epub_selection_note_only=args.fixed_epub_selection_note_only,
                           fixed_epub_fragments_only=args.fixed_epub_fragments_only,
                           fixed_epub_rotation_only=args.fixed_epub_rotation_only,
                           vertical_dock_accessibility_diagnostic=args.vertical_dock_accessibility_diagnostic)


if __name__ == "__main__":
    if not os.environ.get("SEAREADER_SCRATCH"):
        wrapper = ROOT / "scripts" / "with-scratch.py"
        sys.exit(subprocess.call([sys.executable, "-B", str(wrapper), sys.executable, "-B", __file__, *sys.argv[1:]]))
    main()
