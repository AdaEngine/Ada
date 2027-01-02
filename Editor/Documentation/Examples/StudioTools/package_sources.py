"""Package the source examples without including test peers, local state or binaries."""

import argparse
import stat
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXAMPLES = ("Note", "ModelNotes", "ModelNotesChat", "ServiceStatus", "SystemProbe", "Download")


def package(name, destination):
    base = HERE / name
    files = [base / "plugin.json", *sorted((base / "Sources").rglob("*"))]
    sources = [f for f in files[1:] if f.is_file() and f.suffix in (".ada", ".ui")]
    if not any(path.suffix == ".ada" for path in sources):
        raise ValueError(f"No AdaScript entry in {name}")
    archive = destination / (name + ".zip")
    with zipfile.ZipFile(archive, "x") as output:
        for path in [files[0], *sources]:
            if path.resolve() != path or not path.is_file():
                raise ValueError(f"Expected a regular file at {path}")
            entry = zipfile.ZipInfo(path.relative_to(base).as_posix())
            entry.create_system = 3
            entry.external_attr = (stat.S_IFREG | 0o644) << 16
            output.writestr(entry, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
    print(archive)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--only", choices=EXAMPLES)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    for example in ([args.only] if args.only else EXAMPLES):
        package(example, args.destination)
