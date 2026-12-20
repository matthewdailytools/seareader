"""Deterministic checks for the native Android test launch gate."""
import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import verify_android_multilingual as qa


class ProfileCleanupTests(unittest.TestCase):
    def test_release_device_before_next_boot_even_on_failure(self):
        with tempfile.TemporaryDirectory() as root:
            work = Path(root)
            shared = work / "candidate.apk"
            shared.write_bytes(b"shared")
            env = {"ANDROID_AVD_HOME": root, "ANDROID_EMULATOR_HOME": root}
            homes = []

            def simulate(work, sdk, key, isolated, candidate):
                self.assertFalse(any(path.exists() for path in homes))
                home = Path(isolated["ANDROID_EMULATOR_HOME"])
                self.assertEqual(home.parent, work)
                avds = Path(isolated["ANDROID_AVD_HOME"])
                self.assertEqual(avds.parent, home)
                homes.append(home)
                (avds / "userdata-qemu.img").write_bytes(b"temporary")
                (work / f"{key}.log").write_text("evidence")
                self.assertEqual(candidate.read_bytes(), b"shared")
                if key == "tablet":
                    raise RuntimeError("boot failed")

            with patch.object(qa, "run_profile", side_effect=simulate):
                qa.verify_profile(work, None, "phone", env, shared)
                with self.assertRaisesRegex(RuntimeError, "boot failed"):
                    qa.verify_profile(work, None, "tablet", env, shared)
            self.assertEqual(env["ANDROID_AVD_HOME"], root)
            self.assertFalse(any(path.exists() for path in homes))
            self.assertEqual(set(work.iterdir()), {shared, work / "phone.log", work / "tablet.log"})


class PhoneFolioTests(unittest.TestCase):
    def test_touch_targets_and_center_space(self):
        left, right = (0, 0, 112, 104), (608, 0, 720, 104)
        qa.check_phone_folio(left, (112, 0, 608, 104), right, 320)
        for center in ((111, 0, 609, 104), (140, 0, 608, 104), (200, 0, 520, 104),
                       (112, 0, 608, 95), (112, 110, 608, 214)):
            with self.assertRaises(RuntimeError):
                qa.check_phone_folio(left, center, right, 320)


class VerticalOriginalTests(unittest.TestCase):
    def test_only_current_printed_label_counts(self):
        for label in ("Original 23", "原书 23", "原書 23"):
            qa.require_vertical_original({"text": f"7–8 / 8\n{label} · 第二章"}, "23")
        for detail in ("", "第二章 · Original 23", "Original 12", "Original 230", "Original 12、23"):
            with self.assertRaises(RuntimeError):
                qa.require_vertical_original({"text": f"23 / 23\n{detail}"}, "23")


class SplitInstallTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.apks = [Path(temp.name) / name for name in ("base.apk", "arm64.apk")]
        for path, data in zip(self.apks, (b"a", b"b")):
            path.write_bytes(data)

    @patch.object(qa, "run")
    def test_duplicate_content_rejected_before_install(self, install):
        self.apks[1].write_bytes(b"a")
        with self.assertRaisesRegex(RuntimeError, "Duplicate APK content"):
            qa.install_split_apks("phone", ["adb"], self.apks, replace=True)
        install.assert_not_called()

    def verify(self, contents):
        paths = "".join(f"package:/data/{i}.apk\n" for i in range(len(contents)))
        hashes = [hashlib.sha256(data).hexdigest() for data in contents]
        with patch.object(qa, "run") as install, patch("builtins.print"), \
                patch.object(qa.subprocess, "check_output", side_effect=[paths, *hashes]):
            qa.install_split_apks("phone", ["adb"], self.apks, replace=True)
            install.assert_called_once_with("adb", "install-multiple", "-r", *map(str, self.apks))

    def test_only_exact_installed_set_passes_regardless_of_order(self):
        self.verify([b"b", b"a"])
        for contents in ([b"a"], [b"a", b"a"], [b"c", b"d"], [b"a", b"b", b"a"]):
            with self.subTest(contents=contents), self.assertRaisesRegex(RuntimeError, "Installed"):
                self.verify(contents)


class TemporaryUserdataTests(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.sdk = Path(root.name)
        self.avd = self.sdk / "temporary.avd"
        self.avd.mkdir()
        self.target = self.avd / "userdata-qemu.img"
        self.image = self.sdk.joinpath(*qa.system_image_package("phone").split(";"))
        (self.image / "data").mkdir(parents=True)
        self.marker = self.image / "data/empty_data_disk"
        self.marker.touch()
        self.formatter = self.sdk / "emulator/bin64/mkfs.ext4"
        self.formatter.parent.mkdir(parents=True)
        self.formatter.touch(mode=0o700)

    def prepare(self):
        qa.prepare_temporary_userdata(self.sdk, "phone", self.avd)

    @patch.object(qa, "run")
    def test_missing_marker_template_and_existing_images_are_untouched(self, run):
        self.marker.unlink()
        self.prepare()
        self.marker.touch()
        template = self.image / "userdata.img"
        template.write_bytes(b"keep")
        self.prepare()
        template.unlink()
        self.target.write_bytes(b"keep")
        self.prepare()
        self.assertEqual(self.target.read_bytes(), b"keep")
        self.target.unlink()
        self.target.symlink_to(template)
        self.prepare()
        run.assert_not_called()
        self.assertTrue(self.target.is_symlink())
        self.assertFalse(template.exists())

    def factory_image(self, key):
        image = self.sdk.joinpath(*qa.system_image_package(key).split(";"))
        (image / "data/misc").mkdir(parents=True)
        (image / "data/local.prop").write_bytes(b"factory")
        (image / "userdata.img").write_bytes(bytes(1024**2))
        return image

    def test_tablet_preserves_factory_seed_and_formats_only_once(self):
        image = self.factory_image("tablet")
        tool = self.sdk / "platform-tools/mke2fs"
        tool.parent.mkdir()
        tool.touch(mode=0o700)
        config = tool.with_suffix(".conf")
        config.touch()

        def format_disk(*args, env):
            self.assertEqual(args[:5], (str(tool), "-t", "ext4", "-d", str(image / "data")))
            self.assertEqual(env["MKE2FS_CONFIG"], str(config))
            disk = Path(args[-2])
            self.assertEqual(disk.parent.parent, self.avd)
            with disk.open("xb") as stream:
                stream.truncate(2 * 1024**3)

        with patch.object(qa, "run", side_effect=format_disk) as run:
            for _ in range(2):
                qa.prepare_temporary_userdata(self.sdk, "tablet", self.avd)
            run.assert_called_once()
        self.assertEqual(list(self.avd.iterdir()), [self.target])
        self.assertEqual((image / "data/local.prop").read_bytes(), b"factory")
        self.assertEqual((image / "userdata.img").read_bytes(), bytes(1024**2))

    @patch.object(qa, "run")
    def test_ambiguous_factory_data_is_left_to_emulator(self, run):
        image = self.factory_image("tablet")
        tool = self.sdk / "platform-tools/mke2fs"
        tool.parent.mkdir()
        tool.touch(mode=0o700)
        qa.prepare_temporary_userdata(self.sdk, "tablet", self.avd)
        tool.with_suffix(".conf").touch()
        self.factory_image("tablet35")
        qa.prepare_temporary_userdata(self.sdk, "tablet35", self.avd)
        link = image / "data/misc/link"
        link.symlink_to(self.sdk / "missing")
        qa.prepare_temporary_userdata(self.sdk, "tablet", self.avd)
        link.unlink()
        template = image / "userdata.img"
        for payload in (bytes(1024**2 - 1) + b"x", bytes(1024), None):
            if payload is None:
                template.unlink()
            else:
                template.write_bytes(payload)
            qa.prepare_temporary_userdata(self.sdk, "tablet", self.avd)
        run.assert_not_called()
        self.assertEqual(list(self.avd.iterdir()), [])

    def test_invalid_format_and_race_leave_no_partial_image(self):
        def format_disk(*args):
            Path(args[-2]).touch()

        def interrupted(*args):
            format_disk(*args)
            raise OSError("formatter failed")

        with patch.object(qa, "run", side_effect=interrupted), self.assertRaises(OSError):
            self.prepare()
        self.assertEqual(list(self.avd.iterdir()), [])
        with patch.object(qa, "run", side_effect=format_disk), self.assertRaises(RuntimeError):
            self.prepare()
        self.assertEqual(list(self.avd.iterdir()), [])

        def race(*args):
            with Path(args[-2]).open("xb") as stream:
                stream.truncate(2 * 1024**3)
            self.target.write_bytes(b"keep")

        with patch.object(qa, "run", side_effect=race), self.assertRaises(FileExistsError):
            self.prepare()
        self.assertEqual(self.target.read_bytes(), b"keep")
        self.assertEqual(list(self.avd.iterdir()), [self.target])


class HostedWorkOSTests(unittest.TestCase):
    browser = "com.android.chrome"
    host = "perceptive-pine-45-staging.authkit.app"

    def test_chooser_requires_both_browser_packages(self):
        chrome = {"package": qa.APP, "text": "Chrome\ncom.android.chrome"}
        shell = dict(chrome, text="QA Browser\ntest.seareader.browser")
        self.assertIs(qa.alternate_browser_choice([chrome, shell]), shell)
        for nodes in ([chrome], [shell], [chrome, dict(shell, package=self.browser)],
                      [shell, dict(chrome, text="Chrome")], [chrome, dict(shell, text="QA Browser\nother")]):
            self.assertIsNone(qa.alternate_browser_choice(nodes))

    def test_old_chrome_form_cannot_confirm_alternate_launch(self):
        self.assertFalse(qa.hosted_workos_form(self.form(self.host), "test.seareader.browser"))

    def form(self, url, proceed="Continue with email", signup="Sign up"):
        return [
            {"package": self.browser, "resource-id": self.browser + ":id/url_bar", "text": url},
            {"package": self.browser, "text": proceed},
            {"package": self.browser, "content-desc": signup},
            {"package": self.browser, "text": self.host},
        ]

    def test_tenant_in_address_bar_and_both_actions_required(self):
        for url in (self.host, "https://" + self.host + "/sign-in?flow=test"):
            for labels in [("Continue with email ", "Sign up"), ("使用电子邮件继续", "注册"),
                           ("使用電子郵件繼續", "註冊")]:
                with self.subTest(url=url, labels=labels):
                    self.assertTrue(qa.hosted_workos_form(self.form(url, *labels), self.browser))
        for index in range(3):
            nodes = self.form(self.host)
            nodes[index]["package"] = "another.app"
            self.assertFalse(qa.hosted_workos_form(nodes, self.browser))

    def test_page_content_cannot_substitute_for_the_expected_tenant(self):
        for url in ("other.authkit.app", "signin.workos.com", "dashboard.workos.com",
                    "http://" + self.host, self.host + ".invalid", self.host + "@example.org",
                    "example.org/" + self.host, ""):
            with self.subTest(url=url):
                self.assertFalse(qa.hosted_workos_form(self.form(url), self.browser))

    def test_legacy_browser_requires_its_native_https_field(self):
        browser = "org.chromium.webview_shell"
        nodes = self.form("https://" + self.host + "/sign-in?flow=test")
        for node in nodes:
            node["package"] = browser
        nodes[0]["resource-id"] = browser + ":id/url_bar"
        self.assertFalse(qa.hosted_workos_form(nodes, browser))
        nodes[0]["resource-id"] = browser + ":id/url_field"
        self.assertTrue(qa.hosted_workos_form(nodes, browser))
        for index in (1, 2):
            self.assertFalse(qa.hosted_workos_form(nodes[:index] + nodes[index + 1:], browser))
        for url in (self.host, "http://" + self.host, "https://other.authkit.app/"):
            nodes[0]["text"] = url
            self.assertFalse(qa.hosted_workos_form(nodes, browser))

    def test_reject_ambiguous_address_bars_in_either_order(self):
        nodes = self.form(self.host)
        other = dict(nodes[0], text="another.authkit.app")
        self.assertFalse(qa.hosted_workos_form([other, *nodes], self.browser))
        self.assertFalse(qa.hosted_workos_form([*nodes, other], self.browser))


class RestoredFolioTests(unittest.TestCase):
    def test_strict_upgrade_and_cold_reopen_require_the_whole_folio(self):
        for before, after in [("15 / 15", "16 / 16"), ("13–14 / 14", "14 / 14"),
                              ("14 / 14", "13–14 / 14")]:
            for upgrade, strict in [(False, False), (True, True)]:
                with self.subTest(before=before, after=after, upgrade=upgrade):
                    qa.require_restored_folio("book", before, before, upgrade=upgrade, strict=strict)
                    with self.assertRaisesRegex(RuntimeError, "book: final folio changed"):
                        qa.require_restored_folio("book", before, after, upgrade=upgrade, strict=strict)

    def test_layout_engine_update_can_repaginate(self):
        qa.require_restored_folio("book", "15 / 15", "13–14 / 14", upgrade=True, strict=False)


class ReaderAnrTests(unittest.TestCase):
    def test_reader_main_excludes_other_processes_and_worker_threads(self):
        traces = f"""----- pid 101 at 2026-12-15 -----
Cmd line: {qa.APP}:worker
"main" tid=1
  at Worker.run()

----- pid 102 at 2026-12-15 -----
Cmd line: {qa.APP}
"main" tid=1
  at Reader.start()
  at Activity.onCreate()
"binder" tid=2
  at unrelated()
"""
        self.assertEqual(qa.reader_anr_main_thread(traces),
                         '"main" tid=1\n  at Reader.start()\n  at Activity.onCreate()')
        self.assertIsNone(qa.reader_anr_main_thread(traces.replace(qa.APP, "com.android.systemui")))
        self.assertIsNone(qa.reader_anr_main_thread("No ANR has occurred."))

    @patch.object(qa.subprocess, "run")
    def test_recovered_reader_anr_still_fails(self, run):
        event = "12-15 22:58:36.949   569  4466 I am_anr  : [0,4429,{},682114628,Input timeout]"
        run.return_value.stdout = event.format("com.android.systemui")
        qa.check_reader_anr(["adb"])
        run.return_value.stdout += "\n" + event.format(qa.APP)
        with self.assertRaisesRegex(RuntimeError, "SeaReader stopped responding"):
            qa.check_reader_anr(["adb"])

    @patch.object(qa.subprocess, "run")
    def test_cold_stop_catches_late_focus_timeout_before_next_book(self, run):
        ui = qa.AndroidUI(["adb"])
        event = "I am_anr  : [0,123,{},680017476,Input dispatching timed out (FocusEvent)]"
        run.return_value.stdout = event.format(qa.APP + ":worker")

        def stop(*args):
            self.assertEqual(args, ("am", "force-stop", qa.APP))
            run.return_value.stdout += "\n" + event.format(qa.APP)

        with patch.object(ui, "shell", side_effect=stop) as shell:
            with self.assertRaisesRegex(RuntimeError, "FocusEvent"):
                ui.stop_after_reading()
            shell.assert_called_once()
            # An earlier ANR must fail before issuing a new force-stop.
            with self.assertRaisesRegex(RuntimeError, "FocusEvent"):
                ui.stop_after_reading()
            shell.assert_called_once()


class ScreenPollingTests(unittest.TestCase):
    def replay(self, frames, match):
        ui = qa.AndroidUI([])
        dumps = []
        for labels in frames:
            nodes = "".join(f'<node text="{label}"/>' for label in labels)
            dumps.extend(("dumped to: qa.xml", f"<hierarchy>{nodes}</hierarchy>"))
        with patch.object(ui, "shell", side_effect=dumps) as shell:
            result = ui.wait_for_match(match)
            self.assertEqual(shell.call_count, len(dumps))
            return result

    def test_browser_return_waits_for_action_without_stale_error(self):
        def recovered(nodes):
            labels = {node.get("text") for node in nodes}
            return "action" in labels and "error" not in labels

        for frames in ((["error"], ["action", "error"], ["action"]),
                       (["error"], ["other"], ["other"], ["action"]), (["action"],)):
            with self.subTest(frames=frames):
                self.assertIs(self.replay(frames, recovered), True)

    def test_shelf_waits_for_expected_first_row(self):
        self.assertTrue(self.replay([[], ["B", "A"], ["A", "B"]],
                                    lambda nodes: [n.get("text") for n in nodes] == ["A", "B"]))

    def test_leaf_element_and_tuple_starting_with_false_are_matches(self):
        leaf = self.replay([[], ["book"]], lambda nodes: next(iter(nodes), None))
        self.assertEqual(leaf.get("text"), "book")
        self.assertEqual(self.replay([[]], lambda nodes: (False, None)), (False, None))

    def test_persistent_error_times_out_without_exposing_browser_labels(self):
        ui = qa.AndroidUI([])
        xml = '<hierarchy><node text="example.test/?state=private"/></hierarchy>'
        with patch.object(ui, "shell", side_effect=["dumped to: qa.xml", xml]), \
                patch.object(qa.time, "monotonic", side_effect=[0, 1, 2, 101]):
            with self.assertRaisesRegex(RuntimeError, "absent") as raised:
                ui.wait_for_match(lambda nodes: False, timeout=100, include_labels=False)
        self.assertNotIn("private", str(raised.exception))


class LauncherTests(unittest.TestCase):
    def run_gate(self, provider=None, lost_focus=()):
        self.seconds = 0

        def sleep(seconds):
            self.seconds += seconds

        def shell(*args):
            if args == ("ps", "-A"):
                self.assertIsNotNone(provider)
                pid = provider(self.seconds)
                return f"user {pid} 1 S com.google.android.gms.persistent" if pid else ""
            self.assertEqual(args, ("dumpsys", "window"))
            if self.seconds in lost_focus:
                return "mCurrentFocus=null"
            return "mCurrentFocus=Window{a u0 com.android.launcher3/.Launcher}"

        with patch.object(qa.time, "monotonic", lambda: self.seconds), patch.object(qa.time, "sleep", sleep):
            ui = unittest.mock.Mock()
            ui.shell.side_effect = shell
            qa.wait_for_test_launcher(ui, wait_for_fonts=provider is not None)
            ui.tap.assert_not_called()
        return self.seconds

    def test_ordinary_launcher_does_not_need_google_services(self):
        self.assertEqual(self.run_gate(), 3)

    def test_process_replacement_restarts_stability_period(self):
        self.assertEqual(self.run_gate(lambda t: 100 if t < 59 else 300), 124)

    def test_missing_process_and_focus_loss_reset_readiness(self):
        self.assertEqual(self.run_gate(lambda t: None if t == 44 else 100, (70,)), 136)

    def test_missing_provider_cannot_pass(self):
        with self.assertRaisesRegex(RuntimeError, "did not settle"):
            self.run_gate(lambda t: None)
        self.assertEqual(self.seconds, 240)


if __name__ == "__main__":
    unittest.main()
