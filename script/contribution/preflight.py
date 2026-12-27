"""Find conclusive Review blockers without executing validation commands."""

import importlib.util
import os
from pathlib import Path
import shutil
import sys


def executable_missing(root, check, executable):
    # An explicit path may be prepared by an earlier check. Leave it to execution.
    if not executable or Path(executable).name != executable or "\\" in executable:
        return False
    environment = {**os.environ, **check.env}
    if os.name == "nt":
        environment = {key.upper(): value for key, value in environment.items()}
        if environment.get("PATHEXT") != os.environ.get("PATHEXT"):
            return False
    cwd = root / check.cwd
    entries = [Path(entry.strip('"') if os.name == "nt" else entry)
               for entry in environment.get("PATH", os.defpath).split(os.pathsep)]
    paths = [cwd / entry for entry in entries]
    if os.name == "nt":
        # Also allow the parent PATH and Windows search locations outside the child PATH.
        paths.extend(Path.cwd() / entry.strip('"') for entry in os.get_exec_path())
        paths.extend([cwd, Path.cwd(), Path(sys.executable).parent])
        if windows := environment.get("SYSTEMROOT"):
            paths.extend([Path(windows), Path(windows) / "System32", Path(windows) / "System"])
    if shutil.which(executable, path=os.pathsep.join(map(str, paths))):
        return False
    if os.name == "nt":
        # Native lookup can use the exact filename or append .exe independently of PATHEXT.
        names = [executable] if Path(executable).suffix else [executable, executable + ".exe"]
        if any((path / name).is_file() for path in paths for name in names):
            return False
    if check.name in ("runtime-smoke", "platform-matrix", "dependency-review"):
        # An earlier check can prepare executables in a recipe's local search path.
        if any(not entry.is_absolute() for entry in entries) or any(path.is_relative_to(root) for path in paths):
            return False
        try:
            return not any(path.resolve().is_relative_to(root) for path in paths)
        except (OSError, RuntimeError):
            return False
    return True


def prerequisite(root, check):
    if check.status == "blocked":
        return check.reason or "Required environment is unavailable locally"
    if check.status:
        return ""
    if check.name == "secrets" and importlib.util.find_spec("detect_secrets") is None:
        return "Install script/contribution-requirements.txt with this Python interpreter"
    if check.name in ("swift-lint", "swift-analysis", "editor-analysis"):
        executable = "swiftlint"
    else:
        executable = check.argv[0] if check.argv else ""
    if executable_missing(root, check, executable):
        return "Required executable is unavailable: " + executable
    return ""


def print_readiness(root, checks, inventory=False):
    blockers = [(check.name, reason) for check in checks if (reason := prerequisite(root, check))]
    for name, reason in blockers:
        print(f"{'BLOCKED':14} {name}: {reason}", flush=True)
    if inventory:
        print("Planned checks: " + ", ".join(check.name for check in checks))
    if blockers:
        print("Review prerequisites are blocked; no validation checks ran.")
    elif inventory:
        print("Review prerequisites are ready; run Review to collect evidence.")
    return not blockers
