"""Deterministic checks for the native Android test launch gate."""
import unittest
from unittest.mock import patch

import verify_android_multilingual as qa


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
