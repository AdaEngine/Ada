"""Package the graphical x64 Setup from the official portable Windows ZIP."""
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WINDOWS = ROOT / "Editor/Platforms/Windows"
INSTALLER = WINDOWS / "Installer"
FONTS = ROOT / "Editor/Sources/AdaEditor/Assets/Fonts"
OPEN_SANS = ROOT / "Sources/AdaText/Assets/Fonts/opensans"


def build(archive, output):
    with zipfile.ZipFile(archive) as payload:
        receipts = [name for name in payload.namelist() if name.count("/") == 1 and name.endswith("/release.json")]
        if len(receipts) != 1:
            raise RuntimeError("The package must contain exactly one Studio release receipt.")
        receipt = json.loads(payload.read(receipts[0]))
    version = receipt["version"].removeprefix("v")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,79}", version):
        raise RuntimeError(f"Invalid release version: {version}")
    if receipt["target"] != "x86_64-unknown-windows-msvc":
        raise RuntimeError("Setup requires the Windows x64 distribution.")

    framework = Path(os.environ["SystemRoot"]) / "Microsoft.NET/Framework64/v4.0.30319"
    output.mkdir(parents=True, exist_ok=True)
    name = f"AdaStudio-Setup-{version}-windows-x86_64.exe"
    with tempfile.TemporaryDirectory(prefix="setup-", dir=output) as temp:
        work = Path(temp)
        version_file = work / "version"
        version_file.write_text(version, encoding="utf-8")
        # Windows PowerShell 5 detects UTF-8 scripts with a BOM.
        uninstaller = work / "Uninstall-AdaStudio.ps1"
        uninstaller.write_text((INSTALLER / uninstaller.name).read_text(encoding="utf-8"), encoding="utf-8-sig")
        resources = {
            "Setup.xaml": INSTALLER / "Setup.xaml",
            "playground.png": ROOT / "Editor/WebUI/assets/playground/tags/single-player-v1.png",
            "OpenSans-Regular.ttf": OPEN_SANS / "OpenSans-Regular.ttf",
            "OpenSans-Semibold.ttf": OPEN_SANS / "OpenSans-Semibold.ttf",
            "CalSans-Regular.ttf": FONTS / "CalSans-Regular.ttf",
            "MaterialSymbolsRounded-Regular.ttf": FONTS / "MaterialSymbolsRounded-Regular.ttf",
            "JetBrainsMono-Regular.ttf": FONTS / "JetBrainsMono-Regular.ttf",
            "install_studio_windows.ps1": ROOT / "script/install_studio_windows.ps1",
            "Uninstall-AdaStudio.ps1": uninstaller,
            "payload.zip": archive,
            "version": version_file,
        }
        references = (
            framework / "WPF/PresentationFramework.dll", framework / "WPF/PresentationCore.dll",
            framework / "WPF/WindowsBase.dll", framework / "System.Xaml.dll",
            framework / "System.Windows.Forms.dll", framework / "System.Drawing.dll", framework / "System.IO.Compression.dll",
            framework / "System.IO.Compression.FileSystem.dll",
        )
        temporary = work / name
        subprocess.run(
            [str(framework / "csc.exe"), "/nologo", "/target:winexe", "/platform:x64", "/optimize+",
             "/codepage:65001", f"/out:{temporary}", f"/win32icon:{WINDOWS / 'AdaStudio.ico'}",
             f"/win32manifest:{INSTALLER / 'Setup.manifest'}",
             *(f"/r:{reference}" for reference in references),
             *(f"/resource:{path},{key}" for key, path in resources.items()),
             str(INSTALLER / "Setup.cs")],
            check=True,
        )
        destination = output / name
        temporary.replace(destination)
    with destination.open("rb") as file:
        sha256 = hashlib.file_digest(file, "sha256").hexdigest()
    destination.with_suffix(".exe.sha256").write_text(f"{sha256}  {name}\n", encoding="ascii")
    return destination


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    print(build(args.archive.resolve(), args.output.resolve()))
