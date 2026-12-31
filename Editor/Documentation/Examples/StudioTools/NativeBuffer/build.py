"""Build a native Studio plugin without linking to AdaEngine or Studio."""
import argparse
import base64
import hashlib
import json
import os
import platform
import shutil
import stat
import subprocess
import tempfile
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
HEADERS = Path(os.environ.get("ADA_STUDIO_NATIVE_INCLUDE", HERE.parents[3] / "Sources/CStudioSystem/include"))
FUNCTIONS = [
    dict(id="allocate", arguments=["i64"], result="ptr:Buffer", release="destroy", sized=True, writable=True),
    dict(id="verifyBuffer", arguments=["ptr:Buffer"], result="bool"),
    dict(id="destroy", arguments=["ptr:Buffer"], result="void"),
    dict(id="echo", arguments=["utf8"], result="utf8"),
]


def build(stage, headers, fixture=False):
    windows = platform.system() == "Windows"
    if platform.system() not in ("Windows", "Linux") or platform.machine().lower() not in ("amd64", "x86_64"):
        raise ValueError("Build on the target Windows or Linux x64 host")
    compiler = os.environ.get("CXX") or shutil.which("clang++") or "g++"
    target = "windows-x64" if windows else "linux-x64"
    library = "buffer.dll" if windows else "buffer.so"
    dependency = "values.dll" if windows else "libvalues.so"
    functions = FUNCTIONS.copy()
    script = (HERE / "NativeBuffer.ada").read_text(encoding="utf-8")
    panel = (HERE / "Panel.ui").read_text(encoding="utf-8")
    flags = [compiler, "-std=c++17", "-shared", "-I", headers.resolve()]
    if not windows:
        flags += ["-fPIC", "-fvisibility=hidden"]
    with tempfile.TemporaryDirectory() as work:
        scratch = Path(work)
        if fixture:
            log = json.dumps((stage.parent / "lifetime.log").as_posix(), ensure_ascii=False)
            (scratch / "fixture.h").write_text("#define ADA_LIFETIME " + log + "\n", encoding="utf-8")
            flags.extend(["-DADA_FIXTURE", "-I", scratch])
            for action in ("fault", "hang", "stale"):
                if action == "stale":
                    call = "editor.native.read(owner, 0, 1)"
                else:
                    call = f'editor.native.call("clip", "{action}", [])'
                    functions.append(dict(id=action, arguments=[], result="void"))
                script = script.rstrip()[:-1] + f'    func {action}(editor) {{ status = "Testing"; step = "test"; active = {call}; }}\n}}\n'
                panel = panel.replace("actions:\n", f"actions:\n  - {{name: {action}}}\n", 1)
        depflags = [] if windows else ["-Wl,-soname," + dependency]
        subprocess.run([*flags, HERE / "dependency.cpp", *depflags, "-o", dependency], cwd=work, check=True)
        link = ["values.lib"] if windows else ["-L.", "-lvalues", "-Wl,-rpath,$ORIGIN"]
        subprocess.run([*flags, HERE / "adapter.cpp", *link, "-o", library], cwd=work, check=True)
        files = {name: (scratch / name).read_bytes() for name in (dependency, library)}
    files.update({"NativeBuffer.ada": script.encode("utf-8"), "Panel.ui": panel.encode("utf-8")})
    manifest = {
        "extensionID": "org.example.native-buffer", "version": "1.0.0", "protocolVersion": 5,
        "platform": target, "worker": library, "minimumStudioVersion": "0.0.0", "transport": "native",
        "entryPoint": "NativeBuffer.ada", "capability": "studio.system",
        "system": {"kind": "panel", "entry": "NativeBuffer.ada",
                   "modules": [{"id": "clip", "library": library, "dependencies": [dependency], "functions": functions}]},
        "files": {name: hashlib.sha256(value).hexdigest() for name, value in files.items()},
    }
    return manifest, files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--headers", type=Path, default=HEADERS)
    parser.add_argument("--fixture", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--key", type=Path, help="Local 32-byte Ed25519 seed file. Created if missing.")
    parser.add_argument("--output", type=Path, default=Path("NativeBuffer.zip"))
    args = parser.parse_args()
    if args.fixture:
        stage = args.fixture.resolve()
        stage.mkdir()
        manifest, payload = build(stage, args.headers, fixture=True)
        for name, data in payload.items():
            (stage / name).write_bytes(data)
        (stage / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        return
    if not args.key:
        parser.error("Provide --key outside the plugin and the project")
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

    if args.key.exists():
        key = Ed25519PrivateKey.from_private_bytes(args.key.read_bytes())
    else:
        key = Ed25519PrivateKey.generate()
        private = key.private_bytes(serialization.Encoding.Raw, serialization.PrivateFormat.Raw, serialization.NoEncryption())
        with os.fdopen(os.open(args.key, os.O_CREAT | os.O_EXCL | os.O_WRONLY | getattr(os, "O_BINARY", 0), 0o600), "wb") as stream:
            stream.write(private)
    public = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    manifest, files = build(None, args.headers)
    manifest["publisherKey"] = base64.b64encode(public).decode("ascii")
    encoded = json.dumps(manifest, separators=(",", ":"), sort_keys=True).encode()
    files.update({"manifest.json": encoded, "manifest.sig": key.sign(encoded)})
    with zipfile.ZipFile(args.output, "x", zipfile.ZIP_DEFLATED) as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | 0o644) << 16
            archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)
    print("Publisher fingerprint", hashlib.sha256(public).hexdigest())
    print(args.output)


if __name__ == "__main__":
    main()
