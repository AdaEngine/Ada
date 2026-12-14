"""Local publication checks and explicit, still-required CI delegation."""

from dataclasses import replace
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from .repository import safe_path


def validate_target(root, target):
    name, job = target.get("workflow", ""), target.get("job", "")
    if not name.startswith(".github/workflows/") or Path(name).suffix not in (".yml", ".yaml"):
        raise ValueError("CI delegation requires a repository workflow path")
    path = safe_path(root, name)
    try:
        import yaml
    except ImportError as error:
        raise ValueError("CI metadata validation requires the configured tooling environment") from error
    data = yaml.safe_load(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or job not in data.get("jobs", {}):
        raise ValueError("CI job does not exist: " + name + "/" + job)
    events = data.get("on", data.get(True, {}))
    if isinstance(events, str):
        events = [events]
    if not isinstance(events, (dict, list)) or not any(event in events for event in ("push", "pull_request")):
        raise ValueError("CI workflow must run on push or pull_request: " + name)
    if str(data["jobs"][job].get("if", "")).strip().lower() in ("false", "${{ false }}"):
        raise ValueError("CI job is disabled: " + name + "/" + job)
    return {"workflow": name, "job": job}


def unavailable(check):
    if check.status == "blocked":
        return check.reason or "Required environment is unavailable locally"
    if check.status:
        return ""
    if check.name in ("swift-lint", "swift-analysis", "editor-analysis") and not shutil.which("swiftlint"):
        return "SwiftLint is unavailable on the local PATH"
    if check.argv and not shutil.which(check.argv[0]):
        return "Required executable is unavailable on the local PATH: " + check.argv[0]
    return ""


def windows_compiler_log_unsupported():
    """Probe the native log reader independently of the files being reviewed."""
    compiler = shutil.which("swiftc")
    lint = shutil.which("swiftlint")
    if sys.platform != "win32" or not compiler or not lint:
        return False
    try:
        with tempfile.TemporaryDirectory(prefix="ada-swiftlint-") as directory:
            source = Path(directory) / "Probe.swift"
            source.write_text("public func probe(_ value: Int) -> Int { value + 1 }\n", encoding="utf-8")
            command = [compiler, "-v", "-c", str(source), "-module-name", "Probe", "-o", "Probe.obj"]
            built = subprocess.run(command, cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True, encoding="utf-8", timeout=30, check=False)
            if built.returncode or "swift-frontend" not in built.stdout:
                return False
            log = Path(directory) / "build.log"
            log.write_text(subprocess.list2cmdline(command) + "\n" + built.stdout, encoding="utf-8")
            result = subprocess.run([lint, "analyze", "--compiler-log-path", str(log),
                                     "--only-rule", "unused_import", str(source)], cwd=directory,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                    encoding="utf-8", timeout=30, check=False)
            return result.returncode == 0 and result.stdout.strip().endswith(
                "Done analyzing! Found 0 violations, 0 serious in 0 files.")
    except (OSError, UnicodeError, subprocess.TimeoutExpired):
        # Inconclusive probes leave the normal local check mandatory.
        return False


def publication_checks(root, checks, config):
    rules = config.get("pre_push", {}).get("ci_checks", {})
    selected = []
    unsupported_log = None
    for check in checks:
        reason = unavailable(check)
        key = check.delegation or check.name
        rule = rules.get(key)
        if rule and not reason and not check.status and check.name in ("swift-analysis", "editor-analysis"):
            if unsupported_log is None:
                unsupported_log = windows_compiler_log_unsupported()
            if unsupported_log:
                reason = "SwiftLint analyzed zero files in a standalone Windows compiler-log probe"
        if not reason or not rule:
            selected.append(check)
            continue
        if not rule.get("reason", "").strip() or not rule.get("targets"):
            raise ValueError("CI delegation requires a reason and target jobs: " + key)
        targets = [validate_target(root, target) for target in rule["targets"]]
        description = ", ".join(target["workflow"] + "/" + target["job"] for target in targets)
        selected.append(replace(check, status="deferred", ci_targets=targets,
                                reason=reason + "; mandatory CI: " + description))
    return selected


def host_suite_checks(root, checks, config):
    """Delegate only host-bound Python suites, for a CI job whose sibling jobs run them."""
    return [publication_checks(root, [check], config)[0] if check.delegation else check for check in checks]
