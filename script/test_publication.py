"""Local publication gates must never be mistaken for complete task validation."""

import argparse
import ast
import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import textwrap
from pathlib import Path
import unittest
from unittest.mock import patch

from contribution import workflow
from contribution.cli import run_checks, status_code
from contribution.execution import Check, execute, tool_state, write_json
from contribution.profiles import build_checks
from contribution.repository import git, snapshot
from test_contribution import CONFIG, REPO, RepositoryFixture

HOST_SUITES = {
    "script/test_build_studio_windows.py", "script/test_install_studio_macos.py", "script/test_install_studio_windows.py",
    "script/test_prepare_meshlet_lod.py", "script/test_wesl_backend_artifacts.py", "script/test_wesl_transpiler.py",
    "Editor/WebUI/scripts/test_dev_cloud.py", "Tools/3DAssets/test_baked_gi.py", "Tools/3DAssets/test_sdf.py",
    "Tools/Windows/test_build_worker.py",
}


def classes_with_tests(path):
    tree = ast.parse(path.read_text(encoding="utf-8"))
    return {node.name for node in ast.walk(tree) if isinstance(node, ast.ClassDef)
            and any(isinstance(item, (ast.FunctionDef, ast.AsyncFunctionDef)) and item.name.startswith("test_")
                    for item in node.body)}


class PublicationTests(RepositoryFixture):
    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the full tooling environment")
    def test_new_branch_checks_its_diff_from_configured_remote_base(self):
        self.copy_runtime()
        config = self.policy()
        config["pre_push"]["base_ref"] = "refs/remotes/origin/main"
        write_json(self.root / ".agents/validation.json", config)
        (self.root / "legacy.md").write_text("Unrelated historical whitespace  \n")
        git(self.root, "add", ".")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "baseline")
        base = git(self.root, "rev-parse", "HEAD").strip()
        git(self.root, "update-ref", "refs/remotes/origin/main", base)
        (self.root / "design.md").write_text("# Updated design\n")
        git(self.root, "add", "design.md")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "new branch change")
        current = git(self.root, "rev-parse", "HEAD").strip()
        stdin = f"refs/heads/new {current} refs/heads/new {'0' * 40}\n"
        command = [sys.executable, str(self.root / "script/check_contribution.py"), "--root", str(self.root),
                   "hook", "pre-push", "origin", "remote-url"]
        result = subprocess.run(command, cwd=self.root, input=stdin, capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        report = json.loads((self.root / ".build-tools/contribution/hooks/pre-push/report.json").read_text())
        self.assertEqual(report["paths"], ["design.md"])

    def policy(self):
        config = json.loads(json.dumps(CONFIG))
        directory = self.root / ".github/workflows"
        directory.mkdir(parents=True)
        (directory / "native.yml").write_text(
            "on: [push, pull_request]\njobs:\n  native:\n    runs-on: ubuntu-latest\n"
            "    steps:\n      - run: python -m unittest discover\n"
        )
        config["pre_push"] = {"ci_checks": {"platform-matrix": {
            "targets": [{"workflow": ".github/workflows/native.yml", "job": "native"}],
            "reason": "Platform-specific validation runs on its CI host"}}}
        write_json(self.root / ".agents/validation.json", config)
        return config

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_declared_unavailable_check_is_explicitly_deferred(self):
        from contribution.publication import publication_checks
        config = self.policy()
        check = Check("platform-matrix", "platform", status="blocked", reason="Requires CI")
        selected = publication_checks(self.root, [check], config)[0]
        self.assertEqual(selected.status, "deferred")
        self.assertEqual(selected.ci_targets[0]["job"], "native")
        result = execute(selected, self.root, self.root / ".build-tools/logs")
        report = {"purpose": "publication", "checks": [result]}
        self.assertEqual(status_code(report), 2)
        self.assertEqual(status_code(report, publication=True), 0)

    def test_unmapped_missing_tool_remains_blocked(self):
        from contribution.publication import publication_checks
        check = Check("no-adapter", "tests", status="blocked", reason="Missing executable")
        self.assertEqual(publication_checks(self.root, [check], CONFIG)[0].status, "blocked")

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_real_local_failure_is_not_deferred(self):
        from contribution.publication import publication_checks
        config = self.policy()
        check = Check("platform-matrix", "platform", [sys.executable, "-c", "raise SystemExit(1)"])
        selected = publication_checks(self.root, [check], config)[0]
        self.assertFalse(selected.status)
        self.assertEqual(execute(selected, self.root, self.root / ".build-tools/logs")["status"], "failed")

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_nonexistent_ci_job_cannot_authorize_deferral(self):
        from contribution.publication import publication_checks
        config = self.policy()
        config["pre_push"]["ci_checks"]["platform-matrix"]["targets"][0]["job"] = "missing"
        with self.assertRaisesRegex(ValueError, "CI job"):
            publication_checks(self.root, [Check("platform-matrix", "platform", status="blocked")], config)

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_ci_mapping_accepts_scalar_push_event(self):
        from contribution.publication import publication_checks
        config = self.policy()
        path = self.root / ".github/workflows/native.yml"
        path.write_text(path.read_text().replace("on: [push, pull_request]", "on: push"))
        selected = publication_checks(self.root, [Check("platform-matrix", "platform", status="blocked")], config)
        self.assertEqual(selected[0].status, "deferred")

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_windows_analyzer_probe_distinguishes_unsupported_logs_from_failures(self):
        from contribution.publication import publication_checks
        config = self.policy()
        rules = config["pre_push"]["ci_checks"]
        rules["swift-analysis"] = rules["platform-matrix"]
        checks = [Check("swift-analysis", "analysis"), Check("editor-analysis", "analysis"),
                  Check("swift-lint", "style")]
        for status, output, expected in (
            (0, "Done analyzing! Found 0 violations, 0 serious in 0 files.", "deferred"),
            (0, "Done analyzing! Found 0 violations, 0 serious in 1 file.", ""),
            (2, "Done analyzing! Found 0 violations, 0 serious in 0 files.", ""),
            (0, "", ""),
        ):
            compiled = subprocess.CompletedProcess([], 0, stdout="swift-frontend.exe -frontend -c Probe.swift")
            analyzed = subprocess.CompletedProcess([], status, stdout=output)
            with self.subTest(output=output, status=status), patch("sys.platform", "win32"), \
                    patch("contribution.publication.shutil.which", side_effect=lambda name: name), \
                    patch("subprocess.run", side_effect=[compiled, analyzed]):
                selected = publication_checks(self.root, checks, config)
                self.assertEqual(selected[0].status, expected)
                self.assertFalse(selected[1].status)
                self.assertFalse(selected[2].status)
                if expected:
                    self.assertEqual(selected[0].ci_targets, rules["swift-analysis"]["targets"])

    def suite_policy(self, requirement, body="self.assertTrue(True)"):
        config = self.policy()
        (self.root / "test_host.py").write_text(
            "import unittest\n\n\nclass HostTests(unittest.TestCase):\n"
            f"    def test_host(self):\n        {body}\n")
        config["python_suite_requirements"] = {"test_host.py": requirement}
        config["pre_push"]["ci_checks"]["test_host.py"] = {
            "targets": [{"workflow": ".github/workflows/native.yml", "job": "native"}],
            "reason": "This suite runs on its CI host"}
        write_json(self.root / ".agents/validation.json", config)
        return config

    def suite_check(self, config):
        logs = self.root / ".build-tools/logs"
        checks = build_checks(self.root, ["test_host.py"], config, logs / "paths.json", logs)
        return next(check for check in checks if check.name.startswith("python-tests"))

    def test_suite_without_its_prerequisite_is_blocked_and_names_it(self):
        for requirement, named in (({"platforms": ["unsupported-host"]}, "unsupported-host"),
                                   ({"environment": ["ADA_ABSENT_SUITE_TOOL"]}, "ADA_ABSENT_SUITE_TOOL"),
                                   ({"executables": [".build-tools/absent-tool"]}, "absent-tool"),
                                   ({"commands": ["ada-absent-command"]}, "ada-absent-command"),
                                   ({"commands": [["ada-absent-one", "ada-absent-two"]]}, "ada-absent-one or ada-absent-two"),
                                   ({"modules": ["ada_absent_module"]}, "ada_absent_module")):
            with self.subTest(requirement=requirement):
                self.temporary.cleanup()
                self.setUp()
                check = self.suite_check(self.suite_policy(requirement, "raise KeyError('prerequisite')"))
                self.assertEqual(check.status, "blocked")
                self.assertIn(named, check.reason)
                result = execute(check, self.root, self.root / ".build-tools/logs")
                self.assertEqual(status_code({"checks": [result]}), 2)

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_unavailable_suite_is_deferred_to_its_named_job_only_for_publication(self):
        from contribution.publication import publication_checks
        config = self.suite_policy({"platforms": ["unsupported-host"]})
        selected = publication_checks(self.root, [self.suite_check(config)], config)[0]
        self.assertEqual(selected.status, "deferred")
        self.assertEqual(selected.ci_targets[0]["job"], "native")
        report = {"purpose": "publication", "checks": [execute(selected, self.root, self.root / ".build-tools/logs")]}
        self.assertEqual(status_code(report, publication=True), 0)
        self.assertEqual(status_code(report), 2)

    def test_unavailable_suite_without_ci_mapping_blocks_publication(self):
        from contribution.publication import publication_checks
        config = self.suite_policy({"platforms": ["unsupported-host"]})
        del config["pre_push"]["ci_checks"]["test_host.py"]
        self.assertEqual(publication_checks(self.root, [self.suite_check(config)], config)[0].status, "blocked")

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_available_suite_runs_and_its_real_failure_is_not_deferred(self):
        from contribution.publication import publication_checks
        config = self.suite_policy({"platforms": [sys.platform], "environment": ["ADA_PRESENT_SUITE_TOOL"],
                                    "executables": [".build-tools/present-tool"], "commands": ["git"]}, "self.fail('real defect')")
        tool = self.root / (".build-tools/present-tool" + (".exe" if sys.platform == "win32" else ""))
        tool.parent.mkdir(parents=True, exist_ok=True)
        tool.write_text("tool")
        with patch.dict(os.environ, {"ADA_PRESENT_SUITE_TOOL": str(tool)}):
            selected = publication_checks(self.root, [self.suite_check(config)], config)[0]
            self.assertFalse(selected.status)
            self.assertEqual(execute(selected, self.root, self.root / ".build-tools/logs")["status"], "failed")

    def test_any_listed_command_and_an_installed_module_satisfy_the_requirement(self):
        check = self.suite_check(self.suite_policy({"modules": ["unittest"], "commands": [["ada-absent-command", "git"]]}))
        self.assertFalse(check.status, check.reason)

    def gated_checks(self, plain="self.assertTrue(True)", gated=("GatedTests",), module="ada_absent_module"):
        config = self.suite_policy({"modules": [module], "tests": list(gated)})
        (self.root / "test_host.py").write_text(
            "import unittest\n\n\nclass PlainTests(unittest.TestCase):\n"
            f"    def test_plain(self):\n        {plain}\n\n\nclass GatedTests(unittest.TestCase):\n"
            "    def test_gated(self):\n        import ada_absent_module\n")
        logs = self.root / ".build-tools/logs"
        checks = build_checks(self.root, ["test_host.py"], config, logs / "paths.json", logs)
        return config, [check for check in checks if check.name.startswith("python-tests")]

    def run_suite(self, check):
        return execute(check, self.root, self.root / ".build-tools/logs")

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_only_the_gated_classes_wait_for_their_prerequisite(self):
        from contribution.publication import publication_checks
        config, checks = self.gated_checks()
        self.assertEqual([check.status for check in checks], ["", "blocked"])
        self.assertIn("ada_absent_module", checks[1].reason)
        self.assertIn("GatedTests", checks[1].reason)
        results = [self.run_suite(check) for check in publication_checks(self.root, checks, config)]
        self.assertEqual([result["status"] for result in results], ["passed", "deferred"])
        self.assertIn("Ran 1 test", (self.root / ".build-tools/logs" / (checks[0].name + ".log")).read_text())
        self.assertEqual(status_code({"purpose": "publication", "checks": results}, publication=True), 0)
        self.assertEqual(status_code({"checks": results}), 2)

    def test_failure_beside_the_gated_classes_still_fails(self):
        _, checks = self.gated_checks(plain="self.fail('real defect')")
        self.assertEqual(self.run_suite(checks[0])["status"], "failed")

    def test_unknown_gated_class_fails_instead_of_running_a_different_set(self):
        _, checks = self.gated_checks(gated=("RenamedTests",))
        self.assertEqual(self.run_suite(checks[0])["status"], "failed")
        self.assertIn("RenamedTests", (self.root / ".build-tools/logs" / (checks[0].name + ".log")).read_text())

    def test_gated_suite_with_its_prerequisite_runs_whole(self):
        _, checks = self.gated_checks(module="unittest")
        self.assertEqual([check.status for check in checks], [""])
        self.assertEqual(self.run_suite(checks[0])["status"], "failed")

    def test_partial_run_imports_from_the_repository_root_like_the_whole_suite(self):
        (self.root / "ada_root_helper.py").write_text("VALUE = 1\n")
        (self.root / "suites").mkdir()
        (self.root / "suites/test_nested.py").write_text(textwrap.dedent("""\
            import unittest

            import ada_root_helper


            class PlainTests(unittest.TestCase):
                def test_plain(self):
                    self.assertEqual(ada_root_helper.VALUE, 1)


            class GatedTests(unittest.TestCase):
                def test_gated(self):
                    pass
            """))
        config = json.loads(json.dumps(CONFIG))
        config["python_suite_requirements"] = {"suites/test_nested.py": {"modules": ["ada_absent_module"], "tests": ["GatedTests"]}}
        logs = self.root / ".build-tools/logs"
        checks = build_checks(self.root, ["suites/test_nested.py"], config, logs / "paths.json", logs)
        partial = next(check for check in checks if check.name == "python-tests-0")
        self.assertEqual(self.run_suite(partial)["status"], "passed", (logs / "python-tests-0.log"))

    def suites_only(self, requirement, files):
        self.copy_runtime()
        config = self.suite_policy(requirement)
        config["profiles"] = {"python": {"paths": ["test_host.py"]}, "platform": {"paths": ["platform.input"]}}
        config["dependency_paths"] = []
        write_json(self.root / ".agents/validation.json", config)
        (self.root / "platform.input").write_text("initial\n")
        command = [sys.executable, str(self.root / "script/check_contribution.py"), "--root", str(self.root),
                   "check", "--suites-only", "--files", *files]
        return subprocess.run(command, cwd=self.root, capture_output=True, text=True, check=False)

    def test_suite_job_runs_the_selected_suites_and_no_other_check(self):
        result = self.suites_only({"commands": ["git"]}, ["test_host.py", "platform.input"])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertRegex(result.stdout, r"PASSED\s+python-tests")
        self.assertNotRegex(result.stdout, r"platform-matrix|secrets|git-diff")

    def test_suite_job_cannot_pass_without_running_its_suite(self):
        for requirement, files in (({"modules": ["ada_absent_module"]}, ["test_host.py"]),
                                   ({"commands": ["git"]}, ["platform.input"])):
            with self.subTest(files=files):
                self.temporary.cleanup()
                self.setUp()
                result = self.suites_only(requirement, files)
                self.assertEqual(result.returncode, 2, result.stdout + result.stderr)

    def test_suite_job_report_is_not_complete_validation_evidence(self):
        from contribution.evidence import validate_checks
        directory = self.root / ".build-tools/contribution/checks/example"
        report = {"purpose": "suites", "checks": [], "paths": ["design.md"]}
        for publication in (False, True):
            with self.assertRaisesRegex(ValueError, "cannot satisfy"):
                validate_checks(self.root, report, directory, CONFIG, publication=publication)

    def test_misspelled_suite_requirement_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "requirement"):
            self.suite_check(self.suite_policy({"platform": ["darwin"]}))

    @unittest.skipUnless(all(importlib.util.find_spec(name) for name in ("yaml", "ruff", "bandit", "detect_secrets")),
                         "Use the full tooling environment")
    def test_ci_runner_delegates_only_host_suites_to_their_jobs(self):
        self.copy_runtime()
        config = self.suite_policy({"platforms": ["unsupported-host"]})
        config["profiles"] = {"python": {"paths": ["test_host.py"]}, "platform": {"paths": ["platform.input"]}}
        config["dependency_paths"] = []
        write_json(self.root / ".agents/validation.json", config)
        (self.root / "platform.input").write_text("initial\n")
        command = [sys.executable, str(self.root / "script/check_contribution.py"), "--root", str(self.root),
                   "check", "--delegate-host-suites", "--files", "test_host.py"]
        result = subprocess.run(command, cwd=self.root, capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertRegex(result.stdout, r"DEFERRED\s+python-tests")
        result = subprocess.run([*command, "platform.input"], cwd=self.root, capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertRegex(result.stdout, r"BLOCKED\s+platform-matrix")

    def test_publication_receipt_cannot_close_task(self):
        self.init_task()
        state = workflow.load_task(self.root, "test")
        write_json(workflow.task_directory(self.root, "test") / "report.json", {
            "purpose": "publication", "snapshot": snapshot(self.root), "tools": tool_state(),
            "task_fingerprint": workflow.evidence_hash(state), "paths": state["paths"], "stage": "review", "checks": []})
        with self.assertRaisesRegex(ValueError, "Publication"):
            workflow.verify(self.root, "test")

    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the full tooling environment")
    def test_deferred_pre_push_still_calls_original_lfs_hook(self):
        self.copy_runtime()
        config = self.policy()
        config["profiles"] = {"platform": {"paths": ["platform.input"]}}
        config["dependency_paths"] = []
        write_json(self.root / ".agents/validation.json", config)
        (self.root / "platform.input").write_text("initial\n")
        git(self.root, "add", ".")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "runtime")
        base = git(self.root, "rev-parse", "HEAD").strip()
        (self.root / "platform.input").write_text("updated\n")
        git(self.root, "add", "platform.input")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "change")
        original = self.root / ".git/hooks/pre-push.ada-original"
        with original.open("w", newline="\n") as script:
            script.write("#!/bin/sh\nmkdir -p .build-tools\ncat > .build-tools/lfs-input\n")
        original.chmod(original.stat().st_mode | 0o111)
        current = git(self.root, "rev-parse", "HEAD").strip()
        stdin = f"refs/heads/main {current} refs/heads/main {base}\n"
        command = [sys.executable, str(self.root / "script/check_contribution.py"), "--root", str(self.root),
                   "hook", "pre-push", "origin", "remote-url"]
        result = subprocess.run(command, cwd=self.root, input=stdin, capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertRegex(result.stdout, r"DEFERRED\s+platform-matrix")
        self.assertEqual((self.root / ".build-tools/lfs-input").read_text(), stdin)
        report = json.loads((self.root / ".build-tools/contribution/hooks/pre-push/report.json").read_text())
        self.assertEqual(report["purpose"], "publication")

    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the full tooling environment")
    def test_publication_cache_is_not_complete_validation_cache(self):
        from contribution.evidence import find_full_report
        self.copy_runtime()
        directory = self.root / ".build-tools/contribution/checks/example"
        args = argparse.Namespace(quick=False, runtime_command=None, platform_command=None, dependency_command=None)
        with contextlib.redirect_stdout(io.StringIO()):
            run_checks(self.root.resolve(), ["design.md"], CONFIG, directory.resolve(), args, purpose="publication")
        self.assertIsNone(find_full_report(self.root, ["design.md"], CONFIG)[0])
        self.assertIsNotNone(find_full_report(self.root, ["design.md"], CONFIG, publication=True)[0])

    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the full tooling environment")
    def test_cache_rejects_deferral_of_an_executable_local_check(self):
        from contribution.evidence import find_full_report
        self.copy_runtime()
        directory = self.root / ".build-tools/contribution/checks/example"
        args = argparse.Namespace(quick=False, runtime_command=None, platform_command=None, dependency_command=None)
        with contextlib.redirect_stdout(io.StringIO()):
            report = run_checks(self.root.resolve(), ["design.md"], CONFIG, directory.resolve(), args, purpose="publication")
        report["checks"][0]["status"] = "deferred"
        write_json(directory / "report.json", report)
        self.assertIsNone(find_full_report(self.root, ["design.md"], CONFIG, publication=True)[0])


class RepositorySuiteTests(unittest.TestCase):
    @unittest.skipUnless(importlib.util.find_spec("yaml"), "CI metadata validation needs the tooling environment")
    def test_every_host_bound_suite_is_run_by_its_required_ci_job(self):
        import yaml
        from contribution.publication import validate_target
        requirements = CONFIG.get("python_suite_requirements", {})
        self.assertLessEqual(HOST_SUITES, set(requirements))
        for suite in requirements:
            self.assertTrue((REPO / suite).is_file(), suite)
            for target in CONFIG["pre_push"]["ci_checks"][suite]["targets"]:
                validate_target(REPO, target)
                data = yaml.safe_load((REPO / target["workflow"]).read_text(encoding="utf-8"))
                job = target["job"]
                commands = [step["run"].split() for step in data["jobs"][job]["steps"]
                            if "check_contribution.py check" in step.get("run", "")]
                self.assertTrue(any(suite in command for command in commands), job + " does not run " + suite)
                for command in commands:
                    self.assertFalse({"--quick", "--publication", "--delegate-host-suites"} & set(command),
                                     job + " does not run its suites in complete validation")
                gate = data["jobs"]["gate"]
                self.assertIn(job, gate["needs"])
                self.assertTrue(any(value == "${{ needs." + job + ".result }}" and f'test "${name}" = success' in step["run"]
                                    for step in gate["steps"] for name, value in step.get("env", {}).items()),
                                "The contributor gate does not require the result of " + job)

    def test_every_collected_suite_defines_tests(self):
        for name in sorted(git(REPO, "ls-files", "--", "*test_*.py").splitlines()):
            path = REPO / name
            if path.name.startswith("test_") and path.is_file():
                self.assertTrue(classes_with_tests(path), name + " is collected but has no tests")

    def test_async_test_methods_count_as_tests(self):
        with tempfile.TemporaryDirectory() as folder:
            suite = Path(folder) / "test_async.py"
            suite.write_text("class AsyncTests:\n    async def test_value(self):\n        pass\n")
            self.assertEqual(classes_with_tests(suite), {"AsyncTests"})

    def test_every_gated_class_exists_in_its_suite(self):
        for suite, requirement in CONFIG["python_suite_requirements"].items():
            self.assertLessEqual(set(requirement.get("tests", [])), classes_with_tests(REPO / suite), suite)


if __name__ == "__main__":
    unittest.main()
