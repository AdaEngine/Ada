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
}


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
                                   ({"commands": ["ada-absent-command"]}, "ada-absent-command")):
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

    def test_every_collected_script_suite_defines_tests(self):
        for path in sorted((REPO / "script").glob("test_*.py")):
            classes = [node for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))) if isinstance(node, ast.ClassDef)]
            self.assertTrue(any(isinstance(item, ast.FunctionDef) and item.name.startswith("test_")
                                for node in classes for item in node.body), path.name + " is collected but has no tests")


if __name__ == "__main__":
    unittest.main()
