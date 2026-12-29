import base64
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile

spec=importlib.util.spec_from_file_location("android",Path(__file__).parents[1]/"android.py")
android=importlib.util.module_from_spec(spec)
spec.loader.exec_module(android)

class AndroidPackagingTests(unittest.TestCase):
    def test_controller_only_project_keeps_vr_and_removes_all_hand_requests(self):
        for profile in ("quest", "pico"):
            with self.subTest(profile=profile), tempfile.TemporaryDirectory() as directory:
                options = android.parser().parse_args(["build", "--openxr", profile])
                options.no_hand_tracking = True
                path = Path(directory) / "AndroidManifest.xml"
                android.write_manifest(path, options)
                names = {node.get(android.ANDROID + "name") for node in ET.parse(path).getroot().iter()}
                self.assertIn("android.hardware.vr.headtracking", names)
                self.assertTrue(names.isdisjoint({"handtracking", "oculus.software.handtracking",
                                                 "com.oculus.permission.HAND_TRACKING"}), "unexpected hand request")

    def test_desktop_xr_environment_does_not_change_default_phone_build(self):
        from unittest.mock import patch
        with patch.dict("os.environ", {"ADAENGINE_OPENXR": "1"}, clear=True):
            self.assertNotIn("ADAENGINE_OPENXR", android.build_env())

    def test_openxr_manifest_profiles_are_isolated(self):
        for profile in ("quest", "pico", None):
            with self.subTest(profile=profile), tempfile.TemporaryDirectory() as directory:
                options = android.parser().parse_args(["build"])
                options.openxr = profile
                path = Path(directory) / "AndroidManifest.xml"
                android.write_manifest(path, options)
                root = ET.parse(path).getroot()
                names = {node.get(android.ANDROID + "name") for node in root.iter()}
                self.assertEqual("android.hardware.vr.headtracking" in names, bool(profile))
                self.assertEqual("org.khronos.openxr.OpenXRRuntimeService" in names, bool(profile))
                self.assertEqual("com.oculus.intent.category.VR" in names, profile == "quest")
                self.assertEqual("com.oculus.supportedDevices" in names, profile == "quest")
                self.assertEqual("com.oculus.permission.HAND_TRACKING" in names, profile == "quest")
                self.assertEqual("oculus.software.handtracking" in names, profile == "quest")
                if profile == "quest":
                    feature = next(node for node in root.findall("uses-feature")
                                   if node.get(android.ANDROID + "name") == "oculus.software.handtracking")
                    self.assertEqual(feature.get(android.ANDROID + "required"), "false")
                self.assertEqual("pvr.app.type" in names, profile == "pico")
                self.assertEqual("handtracking" in names, profile == "pico")

    def test_openxr_rejects_non_arm64_and_unverified_sdk(self):
        options = android.parser().parse_args(["build", "--abi", "all"])
        options.openxr = "pico"
        with self.assertRaisesRegex(android.AndroidError, "arm64"):
            android.validate_options(options)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "openxr_loader_for_android-1.1.65.aar"
            path.write_bytes(b"corrupt")
            with self.assertRaisesRegex(ValueError, "checksum"):
                android.openxr_sdk.prepare(path.parent, "android")

    def test_extension_libraries_preserve_pinned_bytes_and_reject_collisions(self):
        with tempfile.TemporaryDirectory() as temporary:
            project = Path(temporary)
            install = project / "NativeExtensions"
            library = install / "arm64-v8a/libexample.so"
            library.parent.mkdir(parents=True)
            data = b"reviewed native extension"
            library.write_bytes(data)
            digest = base64.b64encode(hashlib.sha256(data).digest()).decode()
            (install / "inventory.json").write_text(json.dumps([
                {"binaries": [{"name": library.name, "sha256": digest}]}
            ]), encoding="utf-8")
            output = project / "staging" / "arm64-v8a"
            output.mkdir(parents=True)
            android.stage_extension_libraries(project, output, "arm64-v8a")
            self.assertEqual((output / library.name).read_bytes(), data)
            with self.assertRaisesRegex(android.AndroidError, "duplicate"):
                android.stage_extension_libraries(project, output, "arm64-v8a")
            (output / library.name).unlink()
            library.write_bytes(b"changed")
            with self.assertRaisesRegex(android.AndroidError, "changed"):
                android.stage_extension_libraries(project, output, "arm64-v8a")
            with self.assertRaisesRegex(android.AndroidError, "arm64-v8a"):
                android.stage_extension_libraries(project, output, "x86_64")
            (install / "inventory.json").unlink()
            with self.assertRaisesRegex(android.AndroidError, "inventory"):
                android.stage_extension_libraries(project, output, "arm64-v8a")

    def test_build_requires_explicit_external_package(self):
        for command in ("build", "run"):
            result = subprocess.run([sys.executable, str(Path(android.__file__)), command], capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertIn("--package is required", result.stderr)
            self.assertIn("Swift package containing the Android entry point", result.stderr)

    def test_apk_preserves_every_manifest_asset_and_utf8_filename(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            binary=root/"bin"
            staging=root/"staging"
            bundle=binary/"Game.resources"/"Assets"
            bundle.mkdir(parents=True)
            (bundle/".gitkeep").touch()
            (bundle/"Текстура 🌈.png").write_bytes(bytes(range(256)))
            (bundle/"material.wesl").write_text("@fragment fn main() {}",encoding="utf-8")
            (bundle/"material.frag.wgsl").write_text("@fragment fn main() {}",encoding="utf-8")
            (bundle/"material.mat").write_text('shader: material.wesl\n',encoding="utf-8")
            (bundle/"opaque.shader").write_bytes(b"\xff")
            android.stage_resources(binary,staging/"assets")
            library=staging/"lib/arm64-v8a/libGame.so"
            library.parent.mkdir(parents=True)
            library.write_bytes(b"native runtime")
            apk=root/"unsigned.apk"
            with zipfile.ZipFile(apk,"w") as archive:
                archive.writestr("AndroidManifest.xml",b"manifest")
            android.append_payload(apk,staging)
            with zipfile.ZipFile(apk) as archive:
                self.assertIsNone(archive.testzip())
                for path in archive.read("assets/bundles/manifest.txt").decode("utf-8").splitlines():
                    self.assertIn("assets/bundles/"+path,archive.namelist())
                asset=archive.getinfo("assets/bundles/Game.resources/Assets/Текстура 🌈.png")
                self.assertTrue(asset.flag_bits & 0x800)
                self.assertEqual(archive.read(asset),bytes(range(256)))
                self.assertEqual(archive.getinfo("lib/arm64-v8a/libGame.so").compress_type,zipfile.ZIP_STORED)

    def test_apk_rejects_legacy_shader_assets_before_writing(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            staging=root/"staging"
            assets=staging/"assets/bundles/Game.resources/Assets"
            assets.mkdir(parents=True)
            apk=root/"unsigned.apk"
            with zipfile.ZipFile(apk,"w") as archive:
                archive.writestr("AndroidManifest.xml",b"manifest")
            original=apk.read_bytes()
            standalone = [(name, "") for name in ("old.glsl","old.VERT","old.frag","old.comp","old.geom","old.tesc","old.tese")]
            containers = [("old.MAT", "parameters:\n    #version 450\n"), ("old.shader", "# pragma stage fragment\n")]
            for name, source in standalone + containers:
                with self.subTest(name=name):
                    shader=assets/name
                    shader.write_text(source,encoding="utf-8")
                    try:
                        with self.assertRaises(android.AndroidError) as failure:
                            android.append_payload(apk,staging)
                        self.assertIn(f"Game.resources/Assets/{name}",str(failure.exception))
                        self.assertIn("WESL",str(failure.exception))
                        self.assertEqual(apk.read_bytes(),original)
                    finally:
                        shader.unlink()

    def test_java_host_dex_and_utf8_resources_share_the_apk(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            staging=root/"staging"
            asset=staging/"assets/bundles/Studio.resources/Привет.txt"
            asset.parent.mkdir(parents=True)
            asset.write_bytes("🙂".encode("utf-8"))
            dex=root/"classes.dex"
            dex.write_bytes(b"dex\n035\0host")
            apk=root/"unsigned.apk"
            with zipfile.ZipFile(apk,"w") as archive:
                archive.writestr("AndroidManifest.xml",b"manifest")
            android.append_payload(apk,staging,[dex])
            with zipfile.ZipFile(apk) as archive:
                self.assertIsNone(archive.testzip())
                self.assertEqual(archive.read("classes.dex"),dex.read_bytes())
                self.assertEqual(archive.read(asset.relative_to(staging).as_posix()),asset.read_bytes())

    def test_preserves_nested_resource_manifest_and_binary_font(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            binary=root/"bin"
            assets=root/"assets"
            bundle=binary/"Game_GameNative.resources"/"Assets"
            bundle.mkdir(parents=True)
            (bundle/"manifest.txt").write_text("game manifest")
            (bundle/"font.ttf").write_bytes(bytes(range(256)))
            android.stage_resources(binary,assets)
            index=(assets/"bundles/manifest.txt").read_text().splitlines()
            self.assertEqual(index,["Game_GameNative.resources/Assets/font.ttf","Game_GameNative.resources/Assets/manifest.txt"])
            self.assertEqual((assets/"bundles/Game_GameNative.resources/Assets/font.ttf").read_bytes(),bytes(range(256)))
            self.assertEqual((assets/"bundles/Game_GameNative.resources/Assets/manifest.txt").read_text(),"game manifest")

    def test_second_abi_does_not_leave_files_deleted_from_bundle(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            binary=root/"bin"
            assets=root/"assets"
            bundle=binary/"Game_GameNative.resources"
            bundle.mkdir(parents=True)
            (bundle/"old.txt").write_text("old")
            android.stage_resources(binary,assets)
            (bundle/"old.txt").unlink()
            (bundle/"new.txt").write_text("new")
            android.stage_resources(binary,assets)
            self.assertFalse((assets/"bundles/Game_GameNative.resources/old.txt").exists())
            self.assertEqual((assets/"bundles/manifest.txt").read_text(),"Game_GameNative.resources/new.txt\n")

    def test_refuses_apk_without_resources(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            (root/"bin").mkdir()
            with self.assertRaises(android.AndroidError):
                android.stage_resources(root/"bin",root/"assets")

    def test_native_activity_manifest_has_exported_entry_and_no_dex_requirement(self):
        with tempfile.TemporaryDirectory() as temporary:
            args=android.parser().parse_args(["build","--label",'Game & "test"'])
            path=Path(temporary)/"AndroidManifest.xml"
            android.write_manifest(path,args)
            manifest=ET.parse(path).getroot()
            app=manifest.find("application")
            self.assertEqual(app.attrib[android.ANDROID+"hasCode"],"false")
            self.assertEqual(app.attrib[android.ANDROID+"label"],'Game & "test"')
            activity=app.find("activity")
            self.assertEqual(activity.attrib[android.ANDROID+"exported"],"true")
            self.assertEqual(activity.find("meta-data").attrib[android.ANDROID+"value"],"AndroidDemo")

    def test_rejects_incompatible_api_level_before_building(self):
        args=android.parser().parse_args(["build","--min-sdk","28"])
        with self.assertRaises(android.AndroidError):
            android.validate_options(args)

    def test_studio_manifest_enables_dex_and_excludes_keystore_backup(self):
        with tempfile.TemporaryDirectory() as temporary:
            source=Path(temporary)/"StudioActivity.java"
            source.write_text("class StudioActivity {}")
            args=android.parser().parse_args([
                "build", "--product", "AdaStudioMobile", "--activity", "org.adaengine.studio.StudioActivity",
                "--java-source", str(source)
            ])
            android.validate_options(args)
            path=Path(temporary)/"AndroidManifest.xml"
            android.write_manifest(path,args)
            app=ET.parse(path).getroot().find("application")
            self.assertEqual(app.attrib[android.ANDROID+"hasCode"],"true")
            self.assertEqual(app.attrib[android.ANDROID+"allowBackup"],"false")
            self.assertEqual(app.find("activity").attrib[android.ANDROID+"name"],"org.adaengine.studio.StudioActivity")
            self.assertEqual(app.find("activity/meta-data").attrib[android.ANDROID+"value"],"AdaStudioMobile")

    def test_custom_activity_requires_source(self):
        args=android.parser().parse_args(["build", "--activity", "org.adaengine.studio.StudioActivity"])
        with self.assertRaisesRegex(android.AndroidError,"--java-source"):
            android.validate_options(args)

    def test_custom_activity_requires_qualified_class_name(self):
        args=android.parser().parse_args(["build", "--activity", "StudioActivity"])
        with self.assertRaisesRegex(android.AndroidError,"fully qualified"):
            android.validate_options(args)

    def test_browser_callback_returns_to_the_existing_activity(self):
        with tempfile.TemporaryDirectory() as temporary:
            source=Path(temporary)/"StudioActivity.java"
            source.write_text("class StudioActivity {}")
            args=android.parser().parse_args([
                "build", "--activity", "org.adaengine.studio.StudioActivity", "--java-source", str(source),
                "--callback-url", "adaeditor://cloud/callback"
            ])
            android.validate_options(args)
            path=Path(temporary)/"AndroidManifest.xml"
            android.write_manifest(path,args)
            activity=ET.parse(path).getroot().find("application/activity")
            self.assertEqual(activity.attrib[android.ANDROID+"launchMode"],"singleTask")
            link=activity.findall("intent-filter")[1]
            self.assertEqual(link.find("data").attrib,{
                android.ANDROID+"scheme":"adaeditor",android.ANDROID+"host":"cloud",android.ANDROID+"path":"/callback"
            })
            self.assertIn("android.intent.category.BROWSABLE",[item.attrib[android.ANDROID+"name"] for item in link.findall("category")])

    def test_callback_without_a_java_host_is_rejected(self):
        args=android.parser().parse_args(["build", "--callback-url", "adaeditor://cloud/callback"])
        with self.assertRaisesRegex(android.AndroidError,"Java host"):
            android.validate_options(args)

if __name__=="__main__":
    unittest.main()

class AndroidSAGASetupTests(unittest.TestCase):
    def test_a_local_saga_checkout_overrides_the_pinned_revision(self):
        with tempfile.TemporaryDirectory() as temporary:
            checkout=Path(temporary)/"SAGA checkout"
            checkout.mkdir()
            (checkout/"Package.swift").write_text("// fixture")
            from unittest.mock import patch
            with patch.dict("os.environ",{"ADAENGINE_SAGA_PACKAGE_PATH":str(checkout)},clear=True):
                env=android.build_env()
            self.assertEqual(env["ADAENGINE_SAGA_PACKAGE_PATH"],str(checkout.resolve()))
            self.assertNotIn("ADAENGINE_DISABLE_SWAN",env)

    def test_without_an_override_the_pinned_revision_is_used(self):
        from unittest.mock import patch
        with patch.dict("os.environ",{},clear=True):
            env=android.build_env()
        self.assertNotIn("ADAENGINE_SAGA_PACKAGE_PATH",env)

    def test_rejects_a_saga_override_without_a_package(self):
        with tempfile.TemporaryDirectory() as temporary:
            from unittest.mock import patch
            with patch.dict("os.environ",{"ADAENGINE_SAGA_PACKAGE_PATH":temporary},clear=True):
                with self.assertRaisesRegex(android.AndroidError,"SAGA checkout not found"):
                    android.build_env()

class AndroidSDKSelectionTests(unittest.TestCase):
    def test_export_staging_does_not_change_sdk_import_paths(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            bundle=root/"sdk.artifactbundle/swift-android"
            bundle.mkdir(parents=True)
            first=android.parser().parse_args(["build","--scratch",str(root/"cache"),"--output",str(root/"stage-one")])
            second=android.parser().parse_args(["build","--scratch",str(root/"cache"),"--output",str(root/"stage-two")])
            self.assertEqual(android.select_swift_sdks(first,bundle),android.select_swift_sdks(second,bundle))
            self.assertEqual((android.select_swift_sdks(first,bundle)/(first.swift_sdk+".artifactbundle")).resolve(),bundle.parent.resolve())
            self.assertFalse((root/"stage-one/swift-sdks").exists())
