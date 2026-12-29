"""Check the real Linux packaging and launcher boundary without compiling Studio."""
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import package_studio_linux as packaging


@unittest.skipUnless(sys.platform == "linux", "Requires a Linux shell and binaries")
class ReleaseInstallTests(unittest.TestCase):
    def test_installer_dispatch(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            for tool in ("AdaEditor", "gravity-lsp", "AdaPackageTool", "liblore.so"):
                shutil.copy2("/bin/true", folder / tool)
            for resource in ("AdaEditor_AdaEditor.resources/Assets", "AdaEngine_AdaRender.resources"):
                (folder / resource).mkdir(parents=True)
            for name in ("NOTICE", "LICENSE.txt", "THIRD-PARTY-NOTICES.txt", "share/swift/LICENSE.txt"):
                (folder / name).parent.mkdir(parents=True, exist_ok=True)
                (folder / name).write_text("fixture", encoding="utf-8")
            metadata = {
                "target": {"triple": platform.machine() + "-unknown-linux-gnu"},
                "paths": {"runtimeLibraryPaths": [], "runtimeResourcePath": str(folder / "lib/swift")},
            }

            def stage_sdk(_engine, _compiler, destination):
                (destination / "AdaScript").mkdir(parents=True)
                shutil.copy2("/bin/true", destination / "AdaScript/gravity")

            with patch.object(packaging, "ensure_lore", return_value=folder), \
                    patch.object(packaging.subprocess, "check_output", return_value=json.dumps(metadata)), \
                    patch.object(packaging.importlib.util, "module_from_spec") as sdk:
                sdk.return_value.stage = stage_sdk
                with patch.object(packaging.importlib.util, "spec_from_file_location"):
                    root = packaging.package(folder, folder, folder / "out", "1.2.3")

            def reject(launcher, *prefix):
                result = subprocess.run(
                    [launcher, *prefix, "install", "../escape", "--format", "json"],
                    text=True, capture_output=True, timeout=10,
                )
                self.assertEqual(result.returncode, 2, "install must reject an invalid tag before invoking AdaEditor")
                self.assertFalse(json.loads(result.stdout)["ok"])

            reject(root / "adastudio")
            reject(root / "ada-studio", "--ada-studio-cli")
            portable = root.parent / ("adastudio-linux-" + platform.machine())
            reject(portable)
            digest = hashlib.sha256(portable.read_bytes()).hexdigest()
            self.assertEqual(Path(str(portable) + ".sha256").read_text().strip(), digest + "  " + portable.name)
            subprocess.run([root / "adastudio", "--version"], check=True, timeout=10)

    def test_normal_launch_does_not_inject_swiftpm_overrides(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            with patch.object(packaging.subprocess, "run"):
                packaging.stage_launchers(root, platform.machine())
            saga = root / "BuildSDK/SAGA"
            saga.mkdir(parents=True)
            (saga / "Package.swift").touch()
            shutil.copy2("/usr/bin/env", root / "AdaEditor")
            environment = os.environ.copy()
            local_overrides = ("ADAENGINE_GRAVITY_PACKAGE_PATH", "ADAENGINE_SAGA_PACKAGE_PATH")
            for name in local_overrides:
                environment.pop(name, None)
            output = subprocess.check_output([root / "ada-studio"], env=environment, text=True, timeout=10)
            launch_environment = dict(line.split("=", 1) for line in output.splitlines() if "=" in line)
            self.assertEqual(launch_environment["ADA_STUDIO_SDK"], str(root / "BuildSDK"))
            for name in local_overrides:
                self.assertNotIn(name, launch_environment)


if __name__ == "__main__":
    unittest.main()
