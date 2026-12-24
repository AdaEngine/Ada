"""Build the optional loopback Playground agent on Linux or inside the Windows WSL worker."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[3]
REVISION = (ROOT / 'Tools/PlaygroundAgent/Sloppy.revision').read_text(encoding='ascii').strip()
if len(REVISION) != 40 or any(char not in '0123456789abcdef' for char in REVISION):
    raise ValueError('Expected a full Sloppy commit ID')
INPUTS = [
    'Packages/SloppyRuntime', 'Packages/SloppyA2UI', 'Packages/SloppyComputerControl',
    'Packages/SloppyMessageContent', 'Packages/SwiftTiktoken', 'Vendor/AnyLanguageModel',
    'Vendor/EventSource', 'Sources/SloppyRuntime', 'Sources/AgentRuntime', 'Sources/PluginSDK', 'Sources/Protocols',
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sloppy', type=Path, default=ROOT.parent / 'Sloppy')
    parser.add_argument('--cache', type=Path, default=Path.home() / '.cache/ada-playground-agent')
    args = parser.parse_args()
    cache = args.cache.resolve()
    cache.mkdir(parents=True, exist_ok=True)
    source = cache / REVISION
    if not source.exists():
        with tempfile.TemporaryDirectory(dir=cache) as directory:
            archive = Path(directory) / 'sloppy.tar'
            subprocess.run(['git', '-C', str(args.sloppy.resolve()), 'archive', '-o', str(archive), REVISION, *INPUTS], check=True)
            with tarfile.open(archive, 'r') as bundle:
                bundle.extractall(Path(directory) / 'source', filter='data')
            (Path(directory) / 'source').rename(source)
    project = cache / 'PlaygroundAgent'
    project.mkdir(exist_ok=True)
    for name in ['Package.swift', 'Package.resolved', 'Sources']:
        item = ROOT / 'Tools/PlaygroundAgent' / name
        if item.is_dir():
            shutil.copytree(item, project / name, dirs_exist_ok=True)
        else:
            shutil.copyfile(item, project / name)
    env = dict(os.environ, ADA_SLOPPY_ROOT=str(source))
    command = ['swift', 'build', '--package-path', str(project), '--force-resolved-versions']
    subprocess.run(command + ['--jobs', '6'], env=env, check=True)
    folder = subprocess.check_output(command + ['--show-bin-path'], env=env, text=True).strip()
    print(Path(folder) / 'PlaygroundAgent')


if __name__ == '__main__':
    main()
