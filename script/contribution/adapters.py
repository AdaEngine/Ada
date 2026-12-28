"""Small adapters for existing tools. Exit 2 means a required prerequisite is missing."""

import base64
from collections import Counter
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import re
import runpy
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile

from .repository import git, safe_path


def content(root, paths):
    errors = []
    for name in paths:
        path = safe_path(root, name)
        if not path.is_file():
            continue
        data = path.read_bytes()
        if b"\0" in data:
            continue
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            continue
        if path.suffix in (".yml", ".yaml") or path.name == "SKILL.md":
            if importlib.util.find_spec("yaml") is None:
                print("PyYAML from the validation requirements is needed for YAML/skill checks")
                return 2
            import yaml
            try:
                if path.name == "SKILL.md":
                    frontmatter = re.match(r"\A---\r?\n(.*?)\r?\n---(?:\r?\n|$)", text, re.DOTALL)
                    metadata = yaml.safe_load(frontmatter[1]) if frontmatter else None
                    if not isinstance(metadata, dict) or metadata.get("name") != path.parent.name or not metadata.get("description"):
                        errors.append(name + ": skill name/description/frontmatter is invalid")
                else:
                    yaml.safe_load(text)
            except yaml.YAMLError:
                errors.append(name + ": invalid YAML (source values omitted)")
        if path.suffix == ".json" and (name.startswith(".agents/") or path.name == "package.json"):
            try:
                json.loads(text)
            except ValueError:
                errors.append(name + ": invalid JSON (source values omitted)")
        for number, line in enumerate(text.splitlines(), 1):
            if line.rstrip(" \t") != line:
                errors.append(f"{name}:{number}: trailing whitespace")
            if re.match(r"^(<{7}|={7}|>{7})(?: |$)", line):
                errors.append(f"{name}:{number}: unresolved merge conflict marker")
        is_spec_design = name.startswith("specs/") and path.name == "spec.md"
        if (name.startswith("Documentation/Designs/") or is_spec_design) and re.search(r"[\u0400-\u052f]", text):
            errors.append(name + ": design documents must be English")
        if path.suffix == ".md":
            for match in re.finditer(r"(?<!!)\[[^\]\n]+\]\(([^)\n]+)\)", text):
                target = match.group(1).strip().strip("<>").split("#", 1)[0]
                if not target or re.match(r"[a-zA-Z][a-zA-Z0-9+.-]*:", target) or " " in target:
                    continue
                if not (path.parent / target).exists():
                    errors.append(name + ": missing local link: " + target)
    print("\n".join(errors) if errors else "Content checks passed")
    return bool(errors)


def reviewed_findings(root, findings):
    exceptions_file = root / ".agents/secret-exceptions.json"
    exceptions = json.loads(exceptions_file.read_text(encoding="utf-8"))["exceptions"] if exceptions_file.is_file() else []
    reviewed = {(entry["path"], entry["type"], entry["fingerprint"]) for entry in exceptions if entry["reason"].strip()}
    return {filename: [item for item in items if (
        Path(filename).relative_to(root).as_posix(), item["type"], "sha1:" + item["hashed_secret"]
    ) not in reviewed] for filename, items in findings.items()}


NATIVE_CONTRACT = "Editor/WebUI/assets/agent-contract.json"
NATIVE_EXPORTER = "Editor/scripts/export-web-agent-contract.py"
GENERATED_CUES = {f"Assets/Audio/{cue}.wav" for cue in ("crash", "flap", "score")}
PCM_HEADER = struct.Struct("<4sI8sIHHIIHH4sI")
MAX_WAV_SAMPLE_BYTES = 48_000 * 60 * 2 * 2  # WAVWriter.maximumSamples, two bytes per sample.
MAX_WAV_BASE64_LENGTH = 4 * ((PCM_HEADER.size + MAX_WAV_SAMPLE_BYTES + 2) // 3)


class NativeContractError(ValueError):
    """A safe diagnostic for invalid generated contract data."""


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise NativeContractError("duplicate JSON field")
    return fields


def wav_text_runs(value):
    if not isinstance(value, str) or len(value) > MAX_WAV_BASE64_LENGTH:
        raise NativeContractError("invalid generated WAV asset")
    try:
        audio = base64.b64decode(value, validate=True)
        riff, size, wave_format, format_size, tag, channels, rate, stride, align, bits, data, samples = PCM_HEADER.unpack_from(audio)
    except (struct.error, ValueError) as error:
        raise NativeContractError("invalid generated WAV asset") from error
    if (
        (riff, wave_format, format_size, tag, bits, data) != (b"RIFF", b"WAVEfmt ", 16, 1, 16, b"data")
        or channels not in (1, 2) or not 8000 <= rate <= 192000
        or align != 2 * channels or stride != rate * align
        or size != len(audio) - 8 or samples != len(audio) - PCM_HEADER.size or not samples or samples % align
        or samples > MAX_WAV_SAMPLE_BYTES
    ):
        raise NativeContractError("invalid generated WAV asset")
    # The native writer emits only the fixed PCM header followed by samples. Keep readable text in the samples.
    return [run.decode("ascii") for run in re.findall(rb"[ -~]+", audio[PCM_HEADER.size:])]


def native_contract_scan_input(root, path):
    try:
        payload = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_fields)
        verifier = runpy.run_path(str(safe_path(root, NATIVE_EXPORTER)))
        verifier["validate"](payload)
        for source in verifier["sources"]():
            safe_path(root, source)
        if payload.get("sourceHashes") != verifier["fingerprints"]():
            raise NativeContractError("stale source hashes; regenerate the native agent contract")
        # All digest values now match the exporter and the actual repository files.
        payload["sourceHashes"] = dict.fromkeys(payload["sourceHashes"])
        for example in payload["examples"]:
            if example.get("id") == "side-scroller-3d":
                assets = example.get("assets", {})
                for name in GENERATED_CUES.intersection(assets):
                    assets[name] = wav_text_runs(assets[name])
        # The detector reads through the platform default text encoding. ASCII JSON is portable.
        return json.dumps(payload, indent=2)
    except NativeContractError:
        raise
    except (AttributeError, KeyError, OSError, TypeError, ValueError) as error:
        raise NativeContractError("invalid native agent contract or unavailable source files") from error


def secrets(root, paths):
    if importlib.util.find_spec("detect_secrets") is None:
        print("Install script/contribution-requirements.txt with this Python interpreter")
        return 2
    from detect_secrets import SecretsCollection
    from detect_secrets.core import scan
    from detect_secrets.settings import transient_settings

    root = Path(root).resolve()
    collection = SecretsCollection()
    # Disable online verification: source and suspected credentials must not leave the machine.
    from detect_secrets.settings import default_settings
    with default_settings() as defaults:
        settings = defaults.json()
    settings["filters_used"] = [item for item in settings["filters_used"]
                                if not item["path"].endswith("is_ignored_due_to_verification_policies")]
    # Example contents are scanned as data. Scanner pragmas embedded in them have no authority.
    contract_settings = {
        **settings,
        "filters_used": [item for item in settings["filters_used"]
                         if item["path"] != "detect_secrets.filters.allowlist.is_line_allowlisted"],
    }
    contract_errors = 0
    with transient_settings(settings):
        for name in paths:
            path = safe_path(root, name)
            if not path.is_file():
                continue
            if path.relative_to(root).as_posix() != NATIVE_CONTRACT:
                collection.scan_file(str(path))
                continue
            try:
                scan_input = native_contract_scan_input(root, path)
            except NativeContractError as error:
                print(f"{NATIVE_CONTRACT}: {error}")
                contract_errors += 1
                continue
            with tempfile.TemporaryDirectory(prefix="ada-contract-scan-") as directory:
                normalized = Path(directory) / path.name
                normalized.write_text(scan_input, encoding="utf-8")
                with transient_settings(contract_settings):
                    for finding in scan.scan_file(str(normalized)):
                        finding.filename = str(path)
                        collection[str(path)].add(finding)
    findings = reviewed_findings(root, collection.json())
    count = sum(len(items) for items in findings.values())
    for filename, items in findings.items():
        for item in items:
            path = Path(filename).relative_to(root).as_posix()
            location = f"{path}:{item['line_number']}" if path != NATIVE_CONTRACT else path
            print(f"{location}: {item['type']} (value redacted)")
    print(f"Secret scanner: {count} findings; heuristic detection is not proof that no secrets exist")
    return bool(count or contract_errors)


def swiftlint_analyzer_environment(compiler_log):
    if sys.platform != "darwin":
        return None
    toolchains = set()
    for line in compiler_log.splitlines():
        if ".xctoolchain/usr/bin/swiftc" not in line:
            continue
        invocation = shlex.shlex(line, posix=True)
        invocation.whitespace_split = True
        try:
            executable = PurePosixPath(next(invocation, ""))
        except ValueError:
            continue
        if executable.is_absolute() and executable.parts[-3:] == ("usr", "bin", "swiftc"):
            toolchain = executable.parents[2]
            if toolchain.suffix == ".xctoolchain":
                toolchains.add(str(toolchain))
    if len(toolchains) != 1:
        return None
    return {**os.environ, "XCODE_DEFAULT_TOOLCHAIN_OVERRIDE": toolchains.pop()}


def swiftlint_compiled_sources(root, compiler_log):
    if sys.platform == "win32":
        compiler_log = compiler_log.replace("\\", "/")
    commands = re.findall(
        r"""(?m)^[ \t]*["']?(?:(?:/|[A-Za-z]:/)[^"'\n]*/)?swift(?:c|-frontend)(?:\.exe)?["']?[ \t]+(-[^\n]+)""",
        compiler_log,
    )
    source_arguments = "\n".join(command for command in commands if re.search(r"(?<!\S)-(?:c|emit-module)(?=\s|$)", command))
    prefixes = "|".join(re.escape(path) for path in sorted({root.as_posix(), root.resolve().as_posix()}))
    return set(re.findall(
        rf"""(?:{prefixes})(?=/((?:Sources|Tests|Tools|Demos|Plugins|Editor)/[^"'\n]*?\.swift)(?=[\s"']|$))""",
        source_arguments,
    ))


def swiftlint_windows_compiler_log(compiler_log, directory):
    """Translate SwiftPM's Windows driver spelling for SwiftLint's log reader."""
    driver = re.compile(
        r"""^[ \t]*(?:"(?:[^"\r\n]*[\\/])?swiftc(?:\.exe)?"|(?:[^\s"]*[\\/])?swiftc(?:\.exe)?)"""
        r"""(?P<arguments>[ \t]+[^\r\n]+)""",
        re.IGNORECASE | re.MULTILINE,
    )
    argument = re.compile(r"""(?:"[^"\r\n]*"|[^\s"]+)+""")
    path_prefix = re.compile(r"""^"?(?:@|-[ILF]|(?!-D)-[\w-]+=)?"?(?P<path>[A-Za-z]:[\\/]|\\{2})""")

    def escaped_path(path):
        prefix = "//" if path.startswith("\\\\") else ""
        if prefix:
            path = path.lstrip("\\")
        return prefix + re.sub(r"\\+", "/", path).replace(" ", "\\ ")

    def source_arguments(value):
        path = directory / value.strip('"')[1:].strip('"')
        if path.name != "sources":
            return ""
        try:
            lines = path.read_text(encoding="utf-8-sig").splitlines()
        except (OSError, ValueError):
            return ""
        sources = [line.strip().strip('"') for line in lines if line.strip()]
        if not all(source.lower().endswith(".swift") and '"' not in source for source in sources):
            return ""
        return " ".join(escaped_path(source) for source in sources)

    def normalize_argument(match):
        value = match[0]
        # SwiftLint splits response files on newlines without unquoting their entries.
        if value.lstrip('"').startswith("@") and (expanded := source_arguments(value)):
            return expanded
        prefix = path_prefix.match(value)
        if not prefix:
            return value
        start = prefix.start("path")
        option = value[:start]
        path = value[start:].removesuffix('"') if '"' in option else value[start:]
        return option.strip('"') + escaped_path(path)

    return driver.sub(lambda match: "swiftc" + argument.sub(normalize_argument, match["arguments"]), compiler_log)


def swiftlint_plugin_commands(compiler_log):
    """Make the driver module name explicit for SwiftPM plugin invocations."""
    module_names = set(re.findall(r" -module-name ([A-Za-z_][A-Za-z_0-9]*)(?=\s|$)", compiler_log))
    commands = []
    for line in compiler_log.splitlines():
        if " -lPackagePlugin " not in line or " -module-name " in line:
            continue
        try:
            arguments = shlex.split(line)
        except ValueError:
            continue
        if not arguments or PurePosixPath(arguments[0]).name != "swiftc" or "-o" not in arguments[:-1]:
            continue
        module = PurePosixPath(arguments[arguments.index("-o") + 1]).name
        if module in module_names:
            commands.append(f"{line} -module-name {module}")
    return commands


def swiftlint_analysis_coverage(root, output, changed, context):
    analyzed = set(re.findall(r"(?m)^Analyzing '([^\n]+)' \(\d+/\d+\)", output))
    counts = Counter(path.name for path in context)
    canonical_root = root.resolve()
    missing = []
    for path in changed:
        canonical_path = path.resolve()
        relative = canonical_path.relative_to(canonical_root)
        labels = {path.as_posix(), (root / relative).as_posix(), canonical_path.as_posix(), relative.as_posix()}
        if counts[path.name] == 1:
            labels.add(path.name)
        if analyzed.isdisjoint(labels):
            missing.append(relative.as_posix())
    if missing:
        print("SwiftLint did not analyze changed files: " + ", ".join(sorted(missing)))
    return not missing


def swiftlint(root, paths, mode, logs, package="."):
    executable = shutil.which("swiftlint")
    if not executable:
        print("SwiftLint is required; use a supported host/CI runner")
        return 2
    if mode == "analyze":
        manifests = [path for path in paths if Path(path).name == "Package.swift"]
        for manifest in manifests:
            # SwiftLint has no module compiler arguments for the SwiftPM manifest interpreter.
            result = subprocess.run(
                ["swift", "package", "--package-path", str(Path(manifest).parent), "dump-package"],
                cwd=root, stdout=subprocess.DEVNULL, check=False,
            )
            if result.returncode:
                return result.returncode
            print(f"SwiftPM validated {manifest}")
        paths = [path for path in paths if path not in manifests]
        if not paths:
            return 0
    original = (root / ".swiftlint.yml").read_text(encoding="utf-8")
    # Preserve project rules, replacing only the path scopes excluded by the parent configuration.
    stripped = re.sub(r"(?m)^(included|excluded):[^\n]*(?:\n(?:[ \t]+[^\n]*|#[^\n]*|[ \t]*))*", "", original)
    def configuration(filename, sources):
        config = Path(logs) / filename
        config.write_text(stripped + "\nincluded: " + json.dumps([str(safe_path(root, p)) for p in sources])
                          + "\nexcluded: []\n", encoding="utf-8")
        return str(config)

    command = [executable, mode, "--strict"]
    config = configuration("swiftlint.yml", paths)
    environment = None
    if mode == "analyze":
        compiler_log = Path(logs) / ("editor-build.log" if package == "Editor" else "swift-build.log")
        if not compiler_log.exists():
            print("SwiftLint analyze requires the current compiler log from swift-build")
            return 2
        text = compiler_log.read_text(encoding="utf-8", errors="replace")
        compiled = swiftlint_compiled_sources(root, text)
        missing = sorted(set(paths) - compiled)
        if missing:
            print("Compiler log has no compilation commands for changed files: " + ", ".join(missing))
            return 2
        environment = swiftlint_analyzer_environment(text)
        analysis_log = swiftlint_windows_compiler_log(text, root / package) if sys.platform == "win32" else text
        plugin_commands = swiftlint_plugin_commands(analysis_log)
        if analysis_log != text or plugin_commands:
            compiler_log = Path(logs) / f"{compiler_log.stem}-swiftlint.log"
            if plugin_commands:
                analysis_log += "\n" + "\n".join(plugin_commands) + "\n"
            compiler_log.write_text(analysis_log, encoding="utf-8")
        command += ["--compiler-log-path", str(compiler_log)]
        # Declaration analysis needs the build's unchanged callers before reporting on changed files.
        rules_block = re.search(r"(?m)^analyzer_rules:\s*\n((?:[ \t]+-[^\n]+\n)+)", original)
        rules = re.findall(r"(?m)^[ \t]+-\s+(\w+)", rules_block[1]) if rules_block else []
        if "unused_declaration" in rules:
            changed = {safe_path(root, path).resolve() for path in paths}
            directories = ["Editor"] if package == "Editor" else ["Sources", "Tests", "Tools", "Demos", "Plugins"]
            sources = set(git(root, "ls-files", "-z", "--", *directories).split("\0"))
            context = sorted(set(paths) | (sources & compiled))
            declaration_config = configuration("swiftlint-declaration-context.yml", context)
            local_rules = [argument for rule in rules if rule != "unused_declaration" for argument in ("--only-rule", rule)]
            local_status = 0
            if local_rules:
                local_log = Path(logs) / "swiftlint-local-analysis.log"
                with local_log.open("wb") as output:
                    local_status = subprocess.run(
                        command + ["--config", config, *local_rules], cwd=root, env=environment,
                        stdout=output, stderr=subprocess.STDOUT, check=False,
                    ).returncode
                local_output = local_log.read_text(encoding="utf-8", errors="replace")
                print(local_output, end="")
                if not swiftlint_analysis_coverage(root, local_output, changed, changed):
                    local_status = local_status or 2
            declaration_status = swiftlint_declaration_diagnostics(
                command, declaration_config, changed, root, logs, environment, context,
            )
            return local_status or declaration_status
    return subprocess.run(command + ["--config", config], cwd=root, env=environment, check=False).returncode


def swiftlint_declaration_diagnostics(command, config, changed, root, logs, environment, context):
    output = Path(logs) / "swiftlint-declaration-context.log"
    with output.open("wb") as diagnostics:
        result = subprocess.run(command + ["--config", config, "--only-rule", "unused_declaration", "--reporter", "json"],
                                cwd=root, env=environment, stdout=subprocess.PIPE, stderr=diagnostics, text=True, encoding="utf-8", check=False)
    (Path(logs) / "swiftlint-declarations.json").write_text(result.stdout, encoding="utf-8")
    coverage = output.read_text(encoding="utf-8", errors="replace")
    if not swiftlint_analysis_coverage(root, coverage, changed, [safe_path(root, path) for path in context]):
        return result.returncode or 2
    if not re.search(r"Done analyzing! .* in [1-9]\d* files?\.", coverage):
        print("SwiftLint did not report analyzing Swift files. See " + str(output))
        return result.returncode or 2
    try:
        violations = json.loads(result.stdout)
    except json.JSONDecodeError:
        print("SwiftLint did not emit its declaration report")
        return result.returncode or 2
    if not isinstance(violations, list) or result.returncode not in (0, 2) or (result.returncode != 0 and not violations):
        print("SwiftLint declaration analysis did not complete")
        return result.returncode or 2
    affected = [entry for entry in violations if (root / entry["file"]).resolve() in changed]
    for entry in affected:
        print(f"{entry['file']}:{entry['line']}:{entry['character']}: {entry['severity']}: {entry['reason']} ({entry['rule_id']})")
    print(f"SwiftLint found {len(affected)} declaration violations in changed files ({len(violations)} with compiled reference context)")
    return 2 if affected else 0


def main(root, action, paths_file, logs):
    paths = json.loads(Path(paths_file).read_text(encoding="utf-8"))
    if action == "content":
        return int(content(root, paths))
    if action == "secrets":
        return int(secrets(root, paths))
    if action in ("swift-lint", "swift-analysis", "editor-analysis"):
        selected = [p for p in paths if p.endswith(".swift") and safe_path(root, p).is_file()]
        if action != "swift-lint":
            selected = [p for p in selected if p.startswith("Editor/") == (action == "editor-analysis")]
        if not selected:
            print("No existing Swift files selected; compiler validation is still required for deletions")
            return 0
        return swiftlint(root, selected, "lint" if action == "swift-lint" else "analyze", logs,
                         "Editor" if action == "editor-analysis" else ".")
    raise ValueError("Unknown adapter: " + action)
