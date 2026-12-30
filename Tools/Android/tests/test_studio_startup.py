"""Opt-in cold launch check for the Studio debug APK on a dedicated emulator."""

import os
import re
import subprocess
import time
import unittest


@unittest.skipUnless(os.environ.get("ADA_STUDIO_TEST_SERIAL"), "requires a Studio test emulator")
class StudioStartupTests(unittest.TestCase):
    def test_cold_launch_leaves_input_dispatch_headroom(self):
        serial = os.environ["ADA_STUDIO_TEST_SERIAL"]
        package = "org.adaengine.studio.workflowtest"

        def shell(*args):
            return subprocess.check_output(
                ["adb", "-s", serial, "shell", *args], text=True, timeout=30
            ).strip()

        self.assertEqual(shell("getprop", "ro.kernel.qemu"), "1")
        shell("am", "force-stop", package)
        start = shell("date", "+%s.000")
        result = shell("am", "start", "-W", "-n", package + "/org.adaengine.studio.StudioActivity")
        self.assertIn("Status: ok", result)
        pid = shell("pidof", package)
        self.assertTrue(pid.isdecimal())
        # Activity Manager reports the native window before Swift builds the world.
        # Wait past the focus timeout so a delayed ANR is visible in the events log.
        time.sleep(6)
        events = shell("logcat", "-d", "-T", start, "-b", "events", "-s", "am_anr:I")
        self.assertNotIn(package, events)
        log = shell("logcat", "-d", "-T", start, "--pid=" + pid, "-v", "epoch", "-s", "AdaEngine:I")

        def timestamp(marker):
            match = re.search(r"(?m)^\s*(\d+\.\d+).*AdaEngine:\s*" + marker, log)
            self.assertIsNotNone(match, log)
            return float(match.group(1))

        elapsed = timestamp("Android active frame") - timestamp("Android native window ready")
        self.assertGreaterEqual(elapsed, 0)
        # Reserve time for first layout, presentation and pending input on this AVD.
        self.assertLess(elapsed, 3.5, log)
        self.assertEqual(shell("pidof", package), pid)
