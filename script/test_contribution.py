"""Behavioral tests for contributor validation; no engine build is needed."""

import hashlib
import json
import importlib.util
import base64
import contextlib
import io
import os
import runpy
import shlex
import shutil
from pathlib import Path
import subprocess
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

from contribution import adapters, hooks, workflow
from contribution.cli import main
from contribution.cli import status_code
from contribution.evidence import find_full_report
from contribution.documentation import is_article
from contribution.execution import Check, execute, has_executed_tests, tool_state, write_json
from contribution.profiles import build_checks, select_profiles
from contribution.repository import changed_files, git, safe_path, snapshot, staged_files

REPO = Path(__file__).resolve().parents[1]
CONFIG = json.loads((REPO / ".agents/validation.json").read_text())


class ProfileTests(unittest.TestCase):
    def test_browser_agent_instructions_do_not_build_frontend(self):
        checks = build_checks(REPO, ["Editor/WebUI/AGENTS.md"], CONFIG, REPO / "files.json", REPO)
        self.assertNotIn("web-analysis-build", [check.name for check in checks])
        self.assertNotIn("runtime-smoke", [check.name for check in checks])
    def test_studio_user_guide_requires_offline_snapshot_validation(self):
        checks = build_checks(REPO, ["Editor/Documentation/EditorGuide.md"], CONFIG, REPO / "files.json", REPO)
        self.assertIn("offline-docs", [check.name for check in checks])
        self.assertNotIn("runtime-smoke", [check.name for check in checks])

    def test_offline_catalog_update_does_not_select_editor_runtime(self):
        checks = build_checks(REPO, ["Editor/Sources/AdaEditor/Assets/Documentation/catalog.json"], CONFIG, REPO / "files.json", REPO)
        self.assertNotIn("editor-tests", [check.name for check in checks])
        self.assertNotIn("runtime-smoke", [check.name for check in checks])
        self.assertIn("offline-docs", [check.name for check in checks])
    def test_user_article_does_not_select_engine_or_gpu_builds(self):
        profiles = select_profiles(["Sources/AdaRender/AdaRender.docc/RayTracing.md"])
        self.assertNotIn("swift", profiles)
        self.assertNotIn("gpu", profiles)
        self.assertNotIn("platform", profiles)
    def test_python_changes_require_analysis_and_tests(self):
        self.assertIn("python", select_profiles(["script/contribution/profiles.py"]))

    def test_public_manifest_requires_platform_validation(self):
        profiles = select_profiles(["Package.swift"])
        self.assertTrue({"swift", "platform"}.issubset(profiles))

    def test_shared_ecs_change_requires_downstream_and_platform_evidence(self):
        checks = build_checks(REPO, ["Sources/AdaECS/World.swift"], CONFIG, REPO / "files.json", REPO)
        self.assertTrue({"editor-tests", "platform-matrix"}.issubset({check.name for check in checks}))

    def test_renderer_requires_real_gpu_and_runtime_checks(self):
        checks = build_checks(REPO, ["Sources/AdaRender/RenderEngine.swift"], CONFIG, REPO / "files.json", REPO)
        gpu = next(check for check in checks if check.name == "gpu")
        self.assertEqual(gpu.argv, ["bash", "script/validate_gpu.sh"])
        self.assertTrue(gpu.tests and gpu.required_output)
        self.assertIn("gpu", CONFIG["pre_push"]["ci_checks"])
        self.assertEqual(next(check for check in checks if check.name == "runtime-smoke").status, "blocked")

    def test_editor_and_root_tests_both_selected_for_shared_change(self):
        checks = build_checks(REPO, ["Sources/AdaUI/View.swift", "Editor/Package.swift"], CONFIG, REPO / "files.json", REPO)
        self.assertTrue({"swift-tests", "editor-tests"}.issubset({check.name for check in checks}))

    def test_windows_swift_checks_limit_compiler_jobs_and_run_tests_serially(self):
        with patch.object(sys, "platform", "win32"):
            checks = build_checks(REPO, ["Sources/AdaUI/View.swift"], CONFIG, REPO / "files.json", REPO)
        commands = {check.name: check.argv for check in checks}
        for prefix in ("swift", "editor"):
            self.assertIn("--jobs", commands[prefix + "-build"])
            self.assertIn("--jobs", commands[prefix + "-tests"])
            self.assertIn("--disable-automatic-resolution", commands[prefix + "-build"])
            self.assertIn("--disable-automatic-resolution", commands[prefix + "-tests"])
            self.assertIn("--no-parallel", commands[prefix + "-tests"])
            self.assertIn("--skip-build", commands[prefix + "-tests"])

    def test_windows_gpu_timeout_keeps_the_full_validation_command(self):
        for platform, seconds in (("win32", 4500), ("linux", 900), ("darwin", 3600)):
            with self.subTest(platform=platform), patch.object(sys, "platform", platform):
                checks = build_checks(REPO, ["Sources/AdaRender/RenderEngine.swift"], CONFIG, REPO / "files.json", REPO)
                gpu = next(check for check in checks if check.name == "gpu")
                self.assertEqual(gpu.timeout, seconds)
                self.assertEqual(gpu.argv, ["bash", "script/validate_gpu.sh"])
                self.assertEqual(gpu.env["ADAENGINE_GPU_TEST_FILTER"], "")
                self.assertTrue(gpu.required_output)

    def test_windows_extends_swift_builds_and_serial_tests(self):
        for platform, build_timeout in (("win32", 1800), ("linux", 900)):
            with self.subTest(platform=platform), patch.object(sys, "platform", platform):
                checks = build_checks(REPO, ["Sources/AdaUI/View.swift"], CONFIG, REPO / "files.json", REPO)
                timeouts = {check.name: check.timeout for check in checks}
                for prefix in ("swift", "editor"):
                    self.assertEqual(timeouts[prefix + "-build"], build_timeout)
                    self.assertEqual(timeouts[prefix + "-analysis"], 900)
                self.assertEqual(timeouts["swift-tests"], 1800 if platform == "win32" else 900)
                self.assertEqual(timeouts["editor-tests"], 1200 if platform == "win32" else 900)

    def test_macos_editor_has_time_to_finish_a_cold_build_and_analysis(self):
        with patch.object(sys, "platform", "darwin"):
            paths = ["Editor/Sources/AdaEditor/StudioTools/EditorAssetStoreGallery.swift", "Sources/AdaScripting/AdaScriptToolRuntime.swift"]
            checks = build_checks(REPO, paths, CONFIG, REPO / "files.json", REPO,
                                  platform_command=["xcodebuild"])
        timeouts = {check.name: check.timeout for check in checks}
        for name in ("editor-build", "editor-tests"):
            self.assertEqual(timeouts[name], 1800)
        self.assertEqual(timeouts["editor-analysis"], 3600)
        self.assertEqual(timeouts["platform-matrix"], 3600)

    def test_macos_full_analyzer_and_gpu_suite_keep_their_coverage_and_time_budget(self):
        with patch.object(sys, "platform", "darwin"):
            checks = build_checks(
                REPO, ["Sources/AdaRender/RenderEngine.swift"], CONFIG, REPO / "files.json", REPO,
            )
        by_name = {check.name: check for check in checks}
        self.assertEqual(by_name["swift-analysis"].timeout, 3600)
        self.assertEqual(by_name["swift-build"].timeout, 900)
        self.assertEqual(by_name["gpu"].timeout, 3600)
        self.assertEqual(by_name["gpu"].env.get("ADAENGINE_GPU_TEST_FILTER"), "")
        self.assertTrue(by_name["gpu"].required_output)

    def test_macos_analyzer_build_includes_changes_to_optional_swift_targets(self):
        for path in ("Plugins/AdaWebExportPlugin/AdaWebExportPlugin.swift", "Tests/AdaPlatformTests/LinuxPlatformTests.swift"):
            with self.subTest(path=path), patch.object(sys, "platform", "darwin"):
                checks = build_checks(REPO, [path], CONFIG, REPO / "files.json", REPO)
                by_name = {check.name: check for check in checks}
                for name in ("swift-build", "swift-tests"):
                    self.assertEqual(by_name[name].env.get("ADAENGINE_CONTRIBUTOR_SWIFT_CONTEXTS"), "1")
                self.assertNotIn("ADAENGINE_WEB_EXPORT", by_name["swift-build"].env)
                self.assertNotIn("ADAENGINE_CONTRIBUTOR_SWIFT_CONTEXTS", by_name["editor-build"].env)
                self.assertEqual(by_name["swift-analysis"].status, "")

    def test_document_change_does_not_build_engine(self):
        checks = build_checks(REPO, ["Documentation/Designs/example.md"], CONFIG, REPO / "files.json", REPO)
        self.assertFalse(any("swift" in check.argv for check in checks))
        self.assertEqual(next(check for check in checks if check.category == "tests").status, "not_applicable")

    def test_validation_policy_change_runs_its_behavioral_suite(self):
        checks = build_checks(REPO, [".agents/validation.json"], CONFIG, REPO / "files.json", REPO)
        self.assertTrue(any("test_contribution.py" in check.argv for check in checks))

    def test_web_change_selects_build_tests_lint_and_runtime(self):
        checks = build_checks(REPO, ["Editor/WebUI/package.json"], CONFIG, REPO / "files.json", REPO)
        names = {check.name for check in checks}
        self.assertTrue({"web-tests", "web-analysis-build", "runtime-smoke", "dependency-review"}.issubset(names))
        self.assertIn("--test-reporter=tap", next(check.argv for check in checks if check.name == "web-tests"))

    def test_explicit_platform_and_dependency_checks_are_executed(self):
        checks = build_checks(REPO, ["Package.swift"], CONFIG, REPO / "files.json", REPO,
                              platform_command=["platform-check"], dependency_command=["advisory-check"])
        self.assertEqual(next(c for c in checks if c.name == "platform-matrix").argv, ["platform-check"])
        self.assertEqual(next(c for c in checks if c.name == "dependency-review").argv, ["advisory-check"])

    def test_swift_test_runtime_recipe_requires_executed_tests(self):
        checks = build_checks(REPO, ["Editor/Sources/AdaEditor/AdaEditorApp.swift"], CONFIG, REPO / "files.json", REPO,
                              runtime=["swift", "test", "--filter", "EditorExternalAssetLibraryTests"])
        self.assertTrue(next(c for c in checks if c.name == "runtime-smoke").tests)


class RepositoryFixture(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="ada workflow with spaces ")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        # Git for Windows enables the file system monitor system-wide. Its daemon can keep a test's pipes open.
        git(self.root, "config", "core.fsmonitor", "false")
        git(self.root, "config", "user.name", "Workflow Test")
        git(self.root, "config", "user.email", "workflow@example.invalid")
        git(self.root, "config", "core.autocrlf", "false")
        git(self.root, "config", "core.whitespace", "cr-at-eol")
        git(self.root, "config", "core.hooksPath", ".git/hooks")
        (self.root / ".gitignore").write_text(".build-tools/\n__pycache__/\n")
        (self.root / ".agents").mkdir()
        write_json(self.root / ".agents/validation.json", CONFIG)
        (self.root / "sample.py").write_text("value = 1\n")
        (self.root / "design.md").write_text("# Design\nExpected behavior.\n")
        (self.root / "plan.md").write_text("# Plan\nImplement behavior.\n")
        git(self.root, "add", ".")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "fixture")

    def init_task(self, kind="maintenance", paths=None):
        state = workflow.initialize(self.root, "test", kind, paths or ["sample.py"], "design.md", "plan.md")
        if kind == "feature":
            workflow.configure_documentation(self.root, "test", ["Sources/Example/Example.docc/Guide.md"],
                                             ["Sources/Example/Example.docc/Example.md"])
            state = workflow.load_task(self.root, "test")
        return state

    def copy_runtime(self):
        (self.root / ".agents").mkdir(exist_ok=True)
        write_json(self.root / ".agents/validation.json", CONFIG)
        shutil.copy2(REPO / ".agents/ruff.toml", self.root / ".agents/ruff.toml")
        (self.root / "script").mkdir(exist_ok=True)
        shutil.copy2(REPO / "script/check_contribution.py", self.root / "script/check_contribution.py")
        shutil.copytree(REPO / "script/contribution", self.root / "script/contribution", ignore=shutil.ignore_patterns("__pycache__"))


class RepositoryTests(RepositoryFixture):
    def test_snapshot_detects_modified_new_deleted_and_staged_files(self):
        previous = snapshot(self.root)
        for action in (
            lambda: (self.root / "sample.py").write_text("value = 2\n"),
            lambda: (self.root / "new file.py").write_text("value = 3\n"),
            lambda: git(self.root, "add", "."),
            lambda: (self.root / "sample.py").unlink(),
        ):
            action()
            current = snapshot(self.root)
            self.assertNotEqual(previous, current)
            previous = current

    def test_generated_evidence_does_not_invalidate_snapshot(self):
        before = snapshot(self.root)
        write_json(self.root / ".build-tools/report.json", {"value": "report"})
        self.assertEqual(before, snapshot(self.root))

    def test_changed_paths_include_untracked_files_with_spaces(self):
        (self.root / "new file.py").write_text("value = 3\n")
        self.assertEqual(changed_files(self.root), ["new file.py"])

    def test_rename_retains_both_source_and_destination_for_profile_selection(self):
        git(self.root, "mv", "sample.py", "renamed.txt")
        self.assertEqual(set(changed_files(self.root)), {"sample.py", "renamed.txt"})

    def test_partial_staging_is_rejected_without_changing_worktree(self):
        (self.root / "sample.py").write_text("value = 2\n")
        git(self.root, "add", "sample.py")
        (self.root / "sample.py").write_text("value = 3\n")
        before = snapshot(self.root)
        with self.assertRaisesRegex(ValueError, "Partially staged"):
            staged_files(self.root)
        self.assertEqual(before, snapshot(self.root))

    def test_safe_path_rejects_escape_and_git_internals(self):
        for name in ("../outside", ".git/config", str(self.root / "sample.py")):
            with self.subTest(name=name), self.assertRaises(ValueError):
                safe_path(self.root, name)


class ExecutionTests(RepositoryFixture):
    def test_checks_discover_their_own_git_repository_when_run_from_a_hook(self):
        foreign_git_dir = str(self.root / "foreign.git")
        check = Check("git-root", "tests", ["git", "rev-parse", "--show-toplevel"])
        with patch.dict(os.environ, {"GIT_DIR": foreign_git_dir}):
            result = execute(check, self.root, self.root / "logs")
        self.assertEqual(result["status"], "passed")
        self.assertEqual(Path(Path(result["log"]).read_text().strip()).resolve(), self.root.resolve())

    def test_deferred_check_does_not_pass_complete_validation(self):
        report = {"purpose": "publication", "checks": [{"status": "deferred"}]}
        self.assertEqual(status_code(report), 2)
    def test_utility_success_cannot_replace_required_gpu_evidence(self):
        result = self.run_check([sys.executable, "-c", "print('Ran 1 test')"], tests=True,
                                required_output=["GPU pixel test passed"])
        self.assertEqual(result["status"], "blocked")

    def run_check(self, command, **kwargs):
        return execute(Check("example", "tests", command, **kwargs), self.root, self.root / ".build-tools/logs")

    def test_failure_is_not_success(self):
        result = self.run_check([sys.executable, "-c", "raise SystemExit(1)"])
        self.assertEqual(result["status"], "failed")
        self.assertEqual(result["exit_code"], 1)

    def test_missing_executable_blocks(self):
        self.assertEqual(self.run_check(["ada-nonexistent-validator-42"])["status"], "blocked")

    def test_timeout_blocks_and_returns(self):
        result = self.run_check([sys.executable, "-c", "import time; time.sleep(10)"], timeout=0.1)
        self.assertEqual(result["status"], "blocked")
        self.assertLess(result["duration_seconds"], 5)

    def test_empty_test_filter_blocks(self):
        result = self.run_check([sys.executable, "-c", "print('Ran 0 tests')"], tests=True)
        self.assertEqual(result["status"], "blocked")

    def test_positive_test_count_passes_and_log_is_kept(self):
        result = self.run_check([sys.executable, "-c", "print('Ran 2 tests')"], tests=True)
        self.assertEqual(result["status"], "passed")
        self.assertIn("Ran 2 tests", Path(result["log"]).read_text())

    def test_supported_test_runners(self):
        for text in ("Ran 1 test", "Test run with 2 tests passed after 1 second.", "# tests 3\n# pass 3", "Executed 4 tests"):
            self.assertTrue(has_executed_tests(text), text)
        self.assertFalse(has_executed_tests("0 tests passed"))

    def test_entirely_skipped_suite_does_not_pass(self):
        self.assertFalse(has_executed_tests("Ran 3 tests\nOK (skipped=3)"))
        self.assertFalse(has_executed_tests("# tests 3\n# pass 0\n# skipped 3"))

    def test_argv_handles_spaces_and_shell_metacharacters(self):
        value = "a file & echo should-not-execute"
        result = self.run_check([sys.executable, "-c", "import sys; print(sys.argv[1])", value])
        self.assertEqual(Path(result["log"]).read_text().strip(), value)


class WorkflowTests(RepositoryFixture):
    def test_existing_human_guides_are_valid_article_sources(self):
        self.assertTrue(is_article(self.root, "Documentation/Tooling.md"))
        self.assertTrue(is_article(self.root, "Documentation/PathTracing.md"))
        for name in ("Documentation/Designs/feature.md", "Documentation/Plans/feature.md",
                     "Documentation/ArchitectureDecisions/decision.md", "Editor/Documentation/AgentGuides/build.md"):
            self.assertFalse(is_article(self.root, name), name)
    def make_user_guide(self):
        article = "Sources/Example/Example.docc/Guide.md"
        navigation = "Sources/Example/Example.docc/Example.md"
        (self.root / article).parent.mkdir(parents=True)
        (self.root / article).write_text("# Guide\nOriginal public behavior.\n")
        (self.root / navigation).write_text("# Example\n## Topics\n- <doc:Guide>\n")
        return article, navigation

    def documented_feature(self):
        article, navigation = self.make_user_guide()
        workflow.initialize(self.root, "test", "feature", ["sample.py"], "design.md", "plan.md")
        workflow.configure_documentation(self.root, "test", [article], [navigation])
        workflow.approve_design(self.root, "test", "Human approval")
        return article, navigation

    def test_feature_cannot_exempt_user_documentation(self):
        workflow.initialize(self.root, "test", "feature", ["sample.py"], "design.md", "plan.md")
        with self.assertRaisesRegex(ValueError, "feature"):
            workflow.configure_documentation(self.root, "test", [], [], "Internal implementation")

    def test_design_document_does_not_count_as_user_article(self):
        self.init_task()
        with self.assertRaisesRegex(ValueError, "user-facing"):
            workflow.configure_documentation(self.root, "test", ["Documentation/Designs/feature.md"], ["README.md"])

    def test_unchanged_user_article_blocks_review(self):
        self.documented_feature()
        with self.assertRaisesRegex(ValueError, "updated"):
            workflow.gate(self.root, workflow.load_task(self.root, "test"), "review")

    def test_changed_article_must_be_discoverable(self):
        article, navigation = self.documented_feature()
        (self.root / article).write_text("# Guide\nEnable the new behavior with the documented option.\n")
        (self.root / navigation).write_text("# Example\nNavigation without the article.\n")
        with self.assertRaisesRegex(ValueError, "navigation"):
            workflow.gate(self.root, workflow.load_task(self.root, "test"), "review")
        (self.root / navigation).write_text("# Example\n## Topics\n- <doc:Guide>\n")
        workflow.gate(self.root, workflow.load_task(self.root, "test"), "review")

    def test_internal_improvement_has_explicit_documentation_reason(self):
        self.init_task("improvement")
        workflow.configure_documentation(self.root, "test", [], [], "Internal algorithm; public behavior is unchanged")
        workflow.approve_design(self.root, "test", "Human approval")
        workflow.gate(self.root, workflow.load_task(self.root, "test"), "review")

    def test_feature_review_must_confirm_documentation_review(self):
        article, _ = self.documented_feature()
        (self.root / article).write_text("# Guide\nDescribe the implemented capability and its limitations.\n")
        state = workflow.load_task(self.root, "test")
        report = {"reviewer": "separate", "context": "independent", "snapshot": snapshot(self.root),
                  "task_fingerprint": workflow.evidence_hash(state), "verdict": "approved", "findings": []}
        with self.assertRaisesRegex(ValueError, "documentation"):
            workflow.record_review(self.root, "test", report)
        report["user_documentation_reviewed"] = True
        workflow.record_review(self.root, "test", report)
    def test_feature_cannot_advance_without_user_article_plan(self):
        workflow.initialize(self.root, "test", "feature", ["sample.py"], "design.md", "plan.md")
        workflow.approve_design(self.root, "test", "Human approval")
        with self.assertRaisesRegex(ValueError, "user documentation"):
            workflow.gate(self.root, workflow.load_task(self.root, "test"), "code")
    def test_scope_normalizes_windows_file_arguments(self):
        self.copy_runtime()
        self.init_task(paths=["design.md"])
        (self.root / "Sources").mkdir()
        (self.root / "Sources/new.py").write_text("value = 2\n")
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(main(["--root", str(self.root), "scope", "--task", "test", "--files", "Sources\\new.py"]), 0)
        state = workflow.load_task(self.root, "test")
        self.assertIn("Sources/new.py", state["paths"])
        workflow.check_scope(self.root, state)

    def run_design_stage(self):
        self.copy_runtime()
        self.init_task(paths=["design.md"])
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(main(["--root", str(self.root), "run", "--task", "test", "--stage", "design"]), 0)
        return workflow.task_directory(self.root, "test") / "report.json"

    def test_matching_earlier_stage_verifies(self):
        self.run_design_stage()
        workflow.verify(self.root, "test", "design")

    def test_removed_check_cannot_verify(self):
        path = self.run_design_stage()
        report = json.loads(path.read_text())
        report["checks"] = []
        write_json(path, report)
        with self.assertRaisesRegex(ValueError, "inventory"):
            workflow.verify(self.root, "test", "design")

    def test_changed_log_cannot_verify(self):
        path = self.run_design_stage()
        report = json.loads(path.read_text())
        Path(report["checks"][0]["log"]).write_text("altered")
        with self.assertRaisesRegex(ValueError, "log is missing or changed"):
            workflow.verify(self.root, "test", "design")

    def test_task_evidence_edit_invalidates_report(self):
        self.run_design_stage()
        state = workflow.load_task(self.root, "test")
        state["tdd_exception"] = "new explanation"
        workflow.save_task(self.root, "test", state)
        with self.assertRaisesRegex(ValueError, "workflow evidence"):
            workflow.verify(self.root, "test", "design")

    @unittest.skipUnless(importlib.util.find_spec("detect_secrets") and importlib.util.find_spec("ruff"), "Use the validation venv for tool integration")
    def test_missing_red_log_blocks_complete_real_workflow(self):
        self.copy_runtime()
        (self.root / "test_sample.py").write_text(
            "import unittest\nfrom sample import value\nclass Example(unittest.TestCase):\n"
            "    def test_value(self): self.assertEqual(value, 2)\n"
        )
        self.init_task("bug", ["sample.py", "test_sample.py"])
        command = [sys.executable, "-B", "-m", "unittest", "discover", "-s", ".", "-p", "test_sample.py"]
        workflow.tdd_cycle(self.root, "test", "red", command, ["test_sample.py"], "1 != 2", "Value should be two")
        (self.root / "sample.py").write_text("value = 2\n")
        workflow.tdd_cycle(self.root, "test", "green", command, ["test_sample.py"])
        captured = io.StringIO()
        with contextlib.redirect_stdout(captured):
            code = main(["--root", str(self.root), "run", "--task", "test", "--stage", "review"])
        self.assertEqual(code, 0, captured.getvalue())
        state = workflow.load_task(self.root, "test")
        workflow.record_review(self.root, "test", {"reviewer": "separate", "context": "separate context",
            "snapshot": snapshot(self.root), "task_fingerprint": workflow.evidence_hash(state), "verdict": "approved", "findings": []})
        workflow.verify(self.root, "test")
        Path(state["tdd"]["red"]["result"]["log"]).unlink()
        with self.assertRaisesRegex(ValueError, "TDD red log"):
            workflow.verify(self.root, "test")

    def test_new_out_of_scope_change_blocks(self):
        state = self.init_task(paths=["design.md"])
        (self.root / "sample.py").write_text("invalid implementation\n")
        with self.assertRaisesRegex(ValueError, "scope"):
            workflow.check_scope(self.root, state)

    def test_feature_requires_human_design_approval(self):
        state = self.init_task("feature")
        with self.assertRaisesRegex(ValueError, "explicit approval"):
            workflow.gate(self.root, state, "plan")
        workflow.approve_design(self.root, "test", "Human approval in test conversation")
        workflow.gate(self.root, workflow.load_task(self.root, "test"), "code")

    def test_design_edit_invalidates_approval(self):
        self.init_task("improvement")
        workflow.approve_design(self.root, "test", "Human approval")
        (self.root / "design.md").write_text("Different requirements\n")
        with self.assertRaisesRegex(ValueError, "changed after"):
            workflow.gate(self.root, workflow.load_task(self.root, "test"), "review")

    def test_existing_task_evidence_is_not_overwritten(self):
        self.init_task()
        with self.assertRaisesRegex(ValueError, "already exists"):
            self.init_task()

    def test_bug_does_not_require_new_design(self):
        state = workflow.initialize(self.root, "bug", "bug", ["sample.py"])
        workflow.gate(self.root, state, "code")

    def test_green_before_red_is_rejected(self):
        self.init_task()
        with self.assertRaisesRegex(ValueError, "Run Red"):
            workflow.tdd_cycle(self.root, "test", "green", [sys.executable, "sample.py"], ["sample.py"])

    def test_tdd_runs_real_regression_then_fix(self):
        (self.root / "test_sample.py").write_text(
            "import unittest\nfrom sample import value\nclass Example(unittest.TestCase):\n"
            "    def test_value(self): self.assertEqual(value, 2)\n"
            "if __name__ == '__main__': unittest.main()\n"
        )
        self.init_task("bug", ["sample.py", "test_sample.py"])
        command = [sys.executable, "test_sample.py"]
        workflow.tdd_cycle(self.root, "test", "red", command, ["test_sample.py"], "1 != 2", "Value should be two")
        (self.root / "sample.py").write_text("value = 2\n")
        # Disable bytecode caching: quick same-size writes can otherwise reuse a timestamp-based pyc.
        command[1:1] = ["-B"]
        with self.assertRaisesRegex(ValueError, "exact command"):
            workflow.tdd_cycle(self.root, "test", "green", command, ["test_sample.py"])

    def test_infrastructure_failure_is_not_red(self):
        self.init_task()
        command = [sys.executable, "-c", "raise ImportError('expected')"]
        with self.assertRaisesRegex(ValueError, "behavioral failure"):
            workflow.tdd_cycle(self.root, "test", "red", command, ["sample.py"], "expected", "Behavior")

    def test_swift_missing_module_is_not_red(self):
        self.init_task()
        command = [sys.executable, "-c", "print('error: no such module MissingDependency'); raise SystemExit(1)"]
        with self.assertRaisesRegex(ValueError, "behavioral failure"):
            workflow.tdd_cycle(self.root, "test", "red", command, ["sample.py"], "no such module", "Behavior")

    def test_complete_tdd_cycle_keeps_production_and_test_evidence(self):
        (self.root / "test_sample.py").write_text(
            "import unittest\nfrom sample import value\nclass Example(unittest.TestCase):\n"
            "    def test_value(self): self.assertEqual(value, 2)\n"
            "if __name__ == '__main__': unittest.main()\n"
        )
        self.init_task("bug", ["sample.py", "test_sample.py"])
        command = [sys.executable, "-B", "test_sample.py"]
        workflow.tdd_cycle(self.root, "test", "red", command, ["test_sample.py"], "1 != 2", "Value should be two")
        (self.root / "sample.py").write_text("value = 2\n")
        workflow.tdd_cycle(self.root, "test", "green", command, ["test_sample.py"])
        (self.root / "sample.py").write_text("value = 1 + 1\n")
        workflow.tdd_cycle(self.root, "test", "refactor", command, ["test_sample.py"])
        state = workflow.load_task(self.root, "test")
        self.assertEqual(set(state["tdd"]), {"red", "green", "refactor"})
        self.assertNotEqual(state["tdd"]["red"]["snapshot"], state["tdd"]["green"]["snapshot"])

    def test_self_review_and_stale_review_rejected(self):
        self.init_task()
        report = {"reviewer": "implementer", "context": "separate", "snapshot": snapshot(self.root),
                  "verdict": "approved", "findings": []}
        with self.assertRaisesRegex(ValueError, "different reviewer"):
            workflow.record_review(self.root, "test", report)
        report.update(reviewer="reviewer", snapshot="outdated")
        with self.assertRaisesRegex(ValueError, "current code"):
            workflow.record_review(self.root, "test", report)

    def test_stale_validation_is_rejected(self):
        self.init_task()
        write_json(workflow.task_directory(self.root, "test") / "report.json",
                   {"snapshot": snapshot(self.root), "tools": tool_state(), "stage": "review", "checks": []})
        (self.root / "sample.py").write_text("value = 2\n")
        with self.assertRaisesRegex(ValueError, "stale"):
            workflow.verify(self.root, "test")


class HookTests(RepositoryFixture):
    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the validation venv for full-profile integration")
    def test_pre_push_preserves_recipes_and_reuses_only_fresh_success(self):
        self.copy_runtime()
        config = dict(CONFIG, runtime_paths=["design.md"])
        write_json(self.root / ".agents/validation.json", config)
        git(self.root, "add", ".")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "runtime")
        base = git(self.root, "rev-parse", "HEAD").strip()
        counter = "from pathlib import Path; from sample import value; assert value == 1; " \
                  "p=Path('.build-tools/counter'); p.write_text(str(int(p.read_text())+1) if p.exists() else '1')"
        recipe = [sys.executable, "-c", counter]
        with contextlib.redirect_stdout(io.StringIO()):
            code = main(["--root", str(self.root), "check", "--files", "design.md", "--runtime-command", json.dumps(recipe)])
        self.assertEqual(code, 0)
        cached, hint = find_full_report(self.root, ["design.md"], config)
        self.assertIsNotNone(cached)
        self.assertEqual(hint["runtime"], recipe)
        (self.root / "design.md").write_text("# Updated design\n")
        git(self.root, "add", "design.md")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "design")
        self.assertIsNone(find_full_report(self.root, ["design.md"], config)[0])
        current = git(self.root, "rev-parse", "HEAD").strip()
        stdin = f"refs/heads/main {current} refs/heads/main {base}\n"
        command = [sys.executable, str(self.root / "script/check_contribution.py"), "--root", str(self.root),
                   "hook", "pre-push", "origin", "remote-url"]
        first = subprocess.run(command, cwd=self.root, input=stdin, capture_output=True, text=True, check=False)
        self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
        self.assertEqual((self.root / ".build-tools/counter").read_text(), "2")
        second = subprocess.run(command, cwd=self.root, input=stdin, capture_output=True, text=True, check=False)
        self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
        self.assertIn("Reused verified full validation", second.stdout)
        self.assertEqual((self.root / ".build-tools/counter").read_text(), "2")

    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the validation venv for secret scanning")
    def test_linked_worktree_commit_scans_linked_content(self):
        self.copy_runtime()
        (self.root / "README.md").write_text("Safe main checkout\n")
        with (self.root / ".gitignore").open("a") as output:
            output.write("linked/\n")
        git(self.root, "add", ".")
        git(self.root, "-c", "commit.gpgsign=false", "commit", "-qm", "runtime")
        git(self.root, "config", "core.hooksPath", str(self.root / ".git/hooks"))
        linked = self.root / "linked"
        git(self.root, "worktree", "add", "-qb", "linked-test", str(linked))
        hooks.install(self.root)
        (linked / "README.md").write_text("-----BEGIN " + "RSA PRIVATE KEY-----\n")
        git(linked, "add", "README.md")
        result = subprocess.run(["git", "-C", str(linked), "-c", "commit.gpgsign=false", "commit", "-qm", "reject synthetic key"],
                                capture_output=True, text=True, check=False)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertRegex(result.stdout + result.stderr, r"FAILED\s+secrets")
        self.assertEqual((self.root / "README.md").read_text(), "Safe main checkout\n")

    def test_original_hook_receives_arguments_stdin_and_preserves_failure(self):
        directory = hooks.hooks_directory(self.root)
        output = self.root / ".build-tools/original-hook.json"
        output.parent.mkdir()
        code = "import json,sys; from pathlib import Path; Path(sys.argv[1]).write_text(json.dumps([sys.argv[2:],sys.stdin.read()])); sys.exit(7)"
        command = " ".join(shlex.quote(arg) for arg in (Path(sys.executable).as_posix(), "-c", code, output.as_posix()))
        path = directory / "pre-push.ada-original"
        with path.open("w", newline="\n") as script:
            script.write('#!/bin/sh\n' + command + ' "$@"\n')
        path.chmod(path.stat().st_mode | 0o111)
        stdin = b"refs/heads/main local refs/heads/main remote\n"
        self.assertEqual(hooks.original(self.root, "pre-push", ["origin", "remote-url"], stdin), 7)
        self.assertEqual(json.loads(output.read_text()), [["origin", "remote-url"], stdin.decode()])
    def test_install_preserves_existing_hook_and_is_idempotent(self):
        directory = hooks.hooks_directory(self.root)
        original = b"#!/bin/sh\n# git lfs original\nexit 0\n"
        (directory / "pre-push").write_bytes(original)
        hooks.install(self.root)
        self.assertEqual((directory / "pre-push.ada-original").read_bytes(), original)
        hooks.install(self.root)
        self.assertEqual((directory / "pre-push.ada-original").read_bytes(), original)
        self.assertIn(hooks.MARKER, (directory / "pre-push").read_text())

    def test_conflict_is_detected_before_mutating_any_hook(self):
        directory = hooks.hooks_directory(self.root)
        (directory / "pre-push").write_text("original")
        (directory / "pre-push.ada-original").write_text("backup")
        with self.assertRaisesRegex(ValueError, "conflict"):
            hooks.install(self.root)
        self.assertFalse((directory / "pre-commit").exists())
        self.assertEqual((directory / "pre-push").read_text(), "original")

    def test_custom_hook_path_is_respected(self):
        git(self.root, "config", "core.hooksPath", ".custom-hooks")
        directory = hooks.install(self.root)
        self.assertEqual(directory, self.root / ".custom-hooks")
        self.assertEqual(git(self.root, "config", "core.hooksPath").strip(), ".custom-hooks")


class AdapterTests(RepositoryFixture):

    def test_root_swiftlint_uses_build_toolchain_and_declared_reference_context(self):
        changed = "Sources/Library/Changed.swift"
        caller = "Tests/LibraryTests/Caller.swift"
        inactive = "Sources/Library/Inactive.swift"
        for name in (changed, caller, inactive):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("func sample() {}\n")
        git(self.root, "add", "Sources", "Tests")
        (self.root / ".swiftlint.yml").write_text(
            "analyzer_rules:\n  - capture_variable\n  - unused_declaration\n  - unused_import\n"
        )
        logs = self.root / "logs"
        logs.mkdir()
        toolchain = "/Applications/Swift Test.xctoolchain"
        compiler = f"{toolchain}/usr/bin/swiftc"
        (logs / "swift-build.log").write_text(
            f'"{compiler}" -c "{(self.root / changed).as_posix()}" "{(self.root / caller).as_posix()}"\n'
        )
        calls = []

        def run(command, **kwargs):
            if command[0] == "git":
                return real_run(command, **kwargs)
            calls.append((command, kwargs))
            if kwargs.get("stdout") == subprocess.PIPE:
                kwargs["stderr"].write(b"Analyzing 'Caller.swift' (1/2)\nAnalyzing 'Changed.swift' (2/2)\n"
                                       b"Done analyzing! Found 1 violation in 2 files.\n")
                outside = {"file": str(self.root / caller), "line": 1, "character": 1, "severity": "error",
                           "reason": "unused", "rule_id": "unused_declaration"}
                return subprocess.CompletedProcess(command, 2, stdout=json.dumps([outside]))
            kwargs["stdout"].write(b"Analyzing 'Changed.swift' (1/1)\n")
            return subprocess.CompletedProcess(command, 0)

        real_run = subprocess.run
        with patch.object(adapters.shutil, "which", return_value="/mock/swiftlint"), \
                patch("sys.platform", "darwin"), patch.object(adapters.subprocess, "run", side_effect=run):
            self.assertEqual(adapters.swiftlint(self.root, [changed], "analyze", logs), 0)

        self.assertEqual(len(calls), 2)
        for _, options in calls:
            self.assertEqual(options["env"]["XCODE_DEFAULT_TOOLCHAIN_OVERRIDE"], toolchain)
        local, _ = calls[0]
        self.assertIn("unused_import", local)
        self.assertIn("capture_variable", local)
        self.assertNotIn("unused_declaration", local)
        declarations, _ = calls[1]
        configuration = Path(declarations[declarations.index("--config") + 1]).read_text(encoding="utf-8")
        included = json.loads(configuration.split("included: ", 1)[1].splitlines()[0])
        self.assertIn(str((self.root / changed).resolve()), included)
        self.assertIn(str((self.root / caller).resolve()), included)
        self.assertNotIn(str((self.root / inactive).resolve()), included)

    def test_windows_swiftlint_adapts_real_driver_arguments_for_both_analyzers(self):
        relative = "Tests/LibraryTests/Changed With Space.swift"
        changed = self.root / relative
        changed.parent.mkdir(parents=True)
        changed.write_text("func sample() {}\n")
        neighbor = changed.with_name("Other Developer's Source.swift")
        neighbor.write_text("func other() {}\n")
        git(self.root, "add", "Tests")
        (self.root / ".swiftlint.yml").write_text("analyzer_rules:\n  - unused_declaration\n  - unused_import\n")
        logs = self.root / "logs"
        logs.mkdir()
        original_log = logs / "swift-build.log"
        compiler = '"C:\\Swift Tools\\usr\\bin\\swiftc.exe"'
        diagnostics = r'warning: generated path C:\Build Cache\sources'
        sources = logs / "SwiftPM build" / "sources"
        sources.parent.mkdir()
        sources.write_text(f'"{changed}"\n"{neighbor}"\n', encoding="utf-8")
        # SwiftPM logs the source-list driver command and the frontend's actual inputs.
        frontend = f'"C:\\Swift Tools\\usr\\bin\\swift-frontend.exe" -frontend -c "{changed}" "{neighbor}"'
        arguments = f'-c "@{sources}" -I"C:\\SDK\'s Includes" -LC:\\Dev\'sSDK\\windows -D "literal\\value"'
        original = f"{diagnostics}\n{compiler} {arguments}\n{frontend}\n"
        original_log.write_text(original, encoding="utf-8")
        analysis_inputs = []
        real_run = subprocess.run

        def run(command, **kwargs):
            if command[0] == "git":
                return real_run(command, **kwargs)
            path = Path(command[command.index("--compiler-log-path") + 1])
            analysis_inputs.append(path.read_text(encoding="utf-8"))
            coverage = b"Analyzing 'Changed With Space.swift' (1/1)\nDone analyzing! Found 0 violations in 1 file.\n"
            if kwargs.get("stdout") == subprocess.PIPE:
                kwargs["stderr"].write(coverage)
                return subprocess.CompletedProcess(command, 0, stdout="[]")
            kwargs["stdout"].write(coverage)
            return subprocess.CompletedProcess(command, 0)

        with patch.object(adapters.shutil, "which", return_value="swiftlint.exe"), \
                patch("sys.platform", "win32"), patch.object(adapters.subprocess, "run", side_effect=run):
            self.assertEqual(adapters.swiftlint(self.root, [relative], "analyze", logs), 0)

        escaped_sources = " ".join(path.as_posix().replace(" ", "\\ ") for path in (changed, neighbor))
        expected = (f'{diagnostics}\nswiftc -c {escaped_sources} '
                    f'-IC:/SDK\'s\\ Includes -LC:/Dev\'sSDK/windows -D "literal\\value"\n{frontend}\n')
        self.assertEqual(analysis_inputs, [expected, expected], "SwiftLint must receive normalized Windows commands")
        self.assertEqual(original_log.read_text(encoding="utf-8"), original)

    def test_swiftlint_ignores_interleaved_linker_output_when_selecting_toolchain(self):
        toolchain = "/Applications/Swift Test.xctoolchain"
        compiler = f'"{toolchain}/usr/bin/swiftc"'
        joined = "/Applications/XcodeDefault.xctoolchain/usr/bin/clang -L /tmp/modules"
        joined += '/Applications/XcodeDefault.xctoolchain/usr/bin/swiftc -V'
        log = f"{compiler} -c Sources/Example.swift\n{joined}\n"
        with patch("sys.platform", "darwin"):
            environment = adapters.swiftlint_analyzer_environment(log)
        self.assertIsNotNone(environment)
        self.assertEqual(environment["XCODE_DEFAULT_TOOLCHAIN_OVERRIDE"], toolchain)

    def test_swiftlint_uses_the_compiled_module_name_for_swiftpm_plugins(self):
        driver = '/Swift.xctoolchain/usr/bin/swiftc -lPackagePlugin "/Test Project/Plugin.swift" -o "/Build/ExportPlugin"'
        frontend = '/Swift.xctoolchain/usr/bin/swift-frontend -frontend -c "/Test Project/Plugin.swift" -module-name ExportPlugin'
        already_named = driver + " -module-name ExportPlugin"
        unobserved = driver.replace("/Build/ExportPlugin", "/Build/UnbuiltPlugin")
        log = f"{driver}\n{frontend}\n{already_named}\n{unobserved}"
        self.assertEqual(adapters.swiftlint_plugin_commands(log), [already_named])

    def test_swiftlint_does_not_accept_same_basename_as_compiler_evidence(self):
        changed = "Sources/Inactive/Changed.swift"
        active = "Sources/Probe/Changed.swift"
        note = f"warning: no compiler arguments for {self.root / changed}\n"
        command = f'swiftc -c "{self.root / active}"\n'
        self.assertEqual(adapters.swiftlint_compiled_sources(self.root, note + command), {active})

    def test_swiftlint_coverage_requires_each_changed_file(self):
        changed = {self.root / "Sources/Changed.swift", self.root / "Sources/New.swift"}
        output = "Analyzing 'Changed.swift' (1/1)\nDone analyzing! Found 0 violations, 0 serious in 1 file.\n"
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertFalse(adapters.swiftlint_analysis_coverage(self.root, output, changed, changed))
        self.assertIn("New.swift", log.getvalue())


    def test_swiftlint_coverage_handles_duplicate_basenames(self):
        changed = self.root / "Sources/Probe/Changed.swift"
        sibling = self.root / "Sources/Other/Changed.swift"
        output = "Analyzing 'Sources/Probe/Changed.swift' (2/2)\n"
        self.assertTrue(adapters.swiftlint_analysis_coverage(self.root, output, {changed}, {changed, sibling}))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(adapters.swiftlint_analysis_coverage(self.root, output, {sibling}, {changed, sibling}))

    def test_secret_exception_matches_one_exact_fingerprint_only(self):
        name = str(self.root / "sample.py")
        fingerprint_key = "_".join(("hashed", "secret"))
        findings = {name: [{"type": "Example", fingerprint_key: "reviewed"},
                           {"type": "Example", fingerprint_key: "different"}]}
        write_json(self.root / ".agents/secret-exceptions.json", {"exceptions": [{
            "path": "sample.py", "type": "Example", "fingerprint": "sha1:reviewed", "reason": "Public checksum"}]})
        self.assertEqual(adapters.reviewed_findings(self.root, findings)[name],
                         [{"type": "Example", fingerprint_key: "different"}])
    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the validation venv for secret scanning")
    def test_native_contract_validates_hashes_and_scans_plaintext_and_pcm(self):
        root = self.root.resolve()
        exporter_name = "Editor/scripts/export-web-agent-contract.py"
        exporter = root / exporter_name
        exporter.parent.mkdir(parents=True)
        shutil.copyfile(REPO / exporter_name, exporter)
        verifier = runpy.run_path(str(exporter))
        for filename in verifier["sources"]():
            source = root / filename
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_bytes(b"Example source.\n")
        name = "Editor/WebUI/assets/agent-contract.json"
        contract = root / name
        contract.parent.mkdir(parents=True)

        def pcm(samples):
            header = struct.pack(
                "<4sI8sIHHIIHH4sI", b"RIFF", len(samples) + 36, b"WAVEfmt ", 16,
                1, 1, 8000, 16000, 2, 16, b"data", len(samples),
            )
            return base64.b64encode(header + samples).decode("ascii")

        asset = "Assets/Audio/flap.wav"
        example = {"id": "side-scroller-3d", "assets": {asset: pcm(b"\0\0" * 250)}}
        payload = {
            "version": 1, "runtimeAPI": 4, "components": [{"typeName": "Example"}],
            "input": {"bindings": ["binding"]}, "api": {"types": ["type"]},
            "examples": [example], "sourceHashes": verifier["fingerprints"](),
        }
        token = "gh" + "p_" + "0123456789abcdefABCDEF0123456789abcdef"
        write_json(contract, payload)

        with contextlib.redirect_stdout(io.StringIO()) as log:
            outcome = adapters.secrets(root, [name])
        self.assertFalse(outcome, log.getvalue())

        payload["notes"] = {"token": token}
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("GitHub", log.getvalue())
        self.assertNotIn(token, log.getvalue())
        payload["notes"] = {"label": chr(0x401), "token": token + " # pragma: allowlist secret"}
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("GitHub", log.getvalue())
        payload.pop("notes")

        example["assets"][asset] = pcm(token.encode("ascii"))
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("GitHub", log.getvalue())
        self.assertNotIn(token, log.getvalue())

        samples = ("sound # pragma: allowlist secret" + chr(0) + token).encode("ascii")
        example["assets"][asset] = pcm(samples + bytes(len(samples) % 2))
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("GitHub", log.getvalue())

        digest = next(iter(verifier["fingerprints"]().values()))
        samples = b"part of the waveform" + bytes(1) + digest.encode("ascii") + bytes(1) + b"end."
        example["assets"][asset] = pcm(samples + bytes(len(samples) % 2))
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("Hex High Entropy String", log.getvalue())

        example["assets"][asset] = "invalid!"
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("WAV", log.getvalue())

        example["assets"][asset] = pcm(b"\0\0" * 250)
        payload["sourceHashes"][next(iter(payload["sourceHashes"]))] = "0" * 64
        write_json(contract, payload)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("stale", log.getvalue())

        contract.write_text('{"sourceHashes": {}, "sourceHashes": {}}', encoding="utf-8")
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertTrue(adapters.secrets(root, [name]))
        self.assertIn("duplicate", log.getvalue())

    def test_conflict_markers_fail_content_check(self):
        (self.root / "design.md").write_text("<<<<<<< HEAD\none\n=======\ntwo\n>>>>>>> branch\n")
        self.assertTrue(adapters.content(self.root, ["design.md"]))
    def test_english_design_policy_and_broken_links_are_checked(self):
        directory = self.root / "Documentation/Designs"
        directory.mkdir(parents=True)
        (directory / "example.md").write_text("# Design\n[Missing](missing.md)\n", encoding="utf-8")
        self.assertTrue(adapters.content(self.root, ["Documentation/Designs/example.md"]))

    def test_deleted_files_do_not_crash_content_validation(self):
        self.assertFalse(adapters.content(self.root, ["deleted.md"]))


class ReviewEfficiencyTests(RepositoryFixture):
    def cli(self, *args):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            try:
                result = main(["--root", str(self.root), *args])
            except SystemExit as error:
                result = error.code
        return result, output.getvalue()

    def test_known_blockers_stop_review_before_running_checks(self):
        self.init_task(paths=["design.md"])
        report = workflow.task_directory(self.root, "test") / "report.json"
        write_json(report, {"previous_report": True})
        checks = [Check("build", "analysis", [sys.executable]),
                  Check("runtime-smoke", "dynamic", status="blocked", reason="Provide a runtime recipe"),
                  Check("swift-build", "analysis", ["ada-nonexistent-preflight-tool"])]
        with patch("contribution.cli.checks_for", return_value=checks), patch("contribution.cli.execute") as run:
            code, output = self.cli("run", "--task", "test", "--stage", "review")
        self.assertEqual(code, 2, "Known prerequisites must block before validation")
        run.assert_not_called()
        self.assertIn("runtime-smoke", output)
        self.assertIn("swift-build", output)
        self.assertEqual(json.loads(report.read_text()), {"previous_report": True})

    def test_standalone_preflight_is_read_only_and_defers_generated_tools(self):
        self.init_task(paths=["design.md"])
        work_directory = self.root / "checkout"
        work_directory.mkdir()
        # An earlier check can prepare commands or data referenced by explicit paths.
        checks = [Check("build", "analysis", [sys.executable]),
                  Check("generated", "tests", ["./created-by-build"], cwd="checkout")]
        with patch("contribution.cli.checks_for", return_value=checks), patch("contribution.cli.execute") as run:
            code, output = self.cli("preflight", "--task", "test")
        self.assertEqual(code, 0, output)
        self.assertIn("generated", output)
        run.assert_not_called()
        self.assertFalse((workflow.task_directory(self.root, "test") / "report.json").exists())

    def test_preflight_sees_executable_in_effective_working_directory(self):
        directory = self.root / "checkout" / "tools"
        directory.mkdir(parents=True)
        name = "ada-fixture-cli" + (".exe" if os.name == "nt" else "")
        executable = directory / name
        executable.write_bytes(b"fixture")
        executable.chmod(0o755)
        self.init_task(paths=["design.md"])
        checks = [Check("recipe", "dynamic", [name], cwd="checkout", env={"PATH": "tools"})]
        with patch("contribution.cli.checks_for", return_value=checks):
            code, output = self.cli("preflight", "--task", "test")
        self.assertEqual(code, 0, output)

    def test_preflight_defers_recipe_tools_generated_in_configured_workspace_paths(self):
        self.init_task(paths=["design.md"])
        checks = [Check("build", "analysis", [sys.executable]),
                  Check("runtime-smoke", "dynamic", ["ada-generated-fixture-tool"],
                        env={"PATH": str(self.root / "generated")})]
        with patch("contribution.cli.checks_for", return_value=checks):
            code, output = self.cli("preflight", "--task", "test")
        self.assertEqual(code, 0, output)
        self.assertIn("runtime-smoke", output)

    @unittest.skipUnless(os.name == "nt", "Windows can launch an exact name outside PATHEXT")
    def test_preflight_accepts_a_windows_executable_with_an_exact_suffix(self):
        directory = self.root / "tools"
        directory.mkdir()
        stem = "ada-windows-fixture-tool"
        for suffix in (".bin", ".exe"):
            (directory / (stem + suffix)).write_bytes(b"fixture")
        self.init_task(paths=["design.md"])
        for command in (stem + ".bin", stem):
            with self.subTest(command=command), patch.dict(os.environ, {"PATHEXT": ".COM"}):
                checks = [Check("tool", "analysis", [command], env={"PATH": str(directory)})]
                with patch("contribution.cli.checks_for", return_value=checks):
                    code, output = self.cli("preflight", "--task", "test")
                self.assertEqual(code, 0, output)

    @unittest.skipUnless(os.name == "nt", "Windows can implicitly search the working directory")
    def test_preflight_defers_generated_tools_in_windows_working_directory(self):
        self.init_task(paths=["design.md"])
        checks = [Check("build", "analysis", [sys.executable]),
                  Check("runtime-smoke", "dynamic", ["ada-generated-fixture-tool.exe"],
                        env={"PATH": str(Path(sys.executable).parent)})]
        with patch("contribution.cli.checks_for", return_value=checks):
            code, output = self.cli("preflight", "--task", "test")
        self.assertEqual(code, 0, output)

    @unittest.skipUnless(importlib.util.find_spec("detect_secrets"), "Use the validation venv for tool integration")
    def test_ready_review_executes_and_verifies_original_profile(self):
        self.copy_runtime()
        self.init_task(paths=["design.md"])
        recipe = [sys.executable, "-c", "from pathlib import Path; assert 'Expected behavior' in Path('design.md').read_text()"]
        options = ["--task", "test", "--runtime-command", json.dumps(recipe)]
        code, output = self.cli("preflight", *options)
        self.assertEqual(code, 0, output)
        code, output = self.cli("run", *options)
        self.assertEqual(code, 0, output)
        directory = workflow.task_directory(self.root.resolve(), "test")
        report = json.loads((directory / "report.json").read_text())
        paths = workflow.load_task(self.root, "test")["paths"]
        planned = build_checks(self.root.resolve(), paths, CONFIG, directory / "paths.json", directory, runtime=recipe)
        self.assertEqual([(check.name, check.argv) for check in planned],
                         [(check["name"], check["command"]) for check in report["checks"]])
        workflow.verify(self.root, "test", "review")

    def test_quick_and_stateless_checks_keep_existing_execution_behavior(self):
        self.init_task(paths=["design.md"])
        checks = [Check("fixture", "tests", status="blocked", reason="Simulated prerequisite")]
        result = {"name": "fixture", "status": "blocked", "reason": "Simulated prerequisite"}
        with patch("contribution.cli.checks_for", return_value=checks), patch("contribution.cli.execute", return_value=result) as run:
            self.assertEqual(self.cli("run", "--task", "test", "--quick")[0], 2)
            self.assertEqual(self.cli("check", "--files", "design.md")[0], 2)
        self.assertEqual(run.call_count, 2)

    def retained_log(self, payload, name="swift-build", category="analysis", status="failed"):
        directory = workflow.task_directory(self.root, "test")
        directory.mkdir(parents=True)
        log = directory / (name + ".log")
        log.write_bytes(payload)
        report = directory / "report.json"
        write_json(report, {"checks": [{"name": name, "status": status, "category": category,
                                       "reason": "Command returned exit code 1", "log": str(log),
                                       "log_sha256": hashlib.sha256(payload).hexdigest()}]})
        return report, log

    def test_diagnostics_preserve_early_errors_and_bound_multibyte_and_long_lines(self):
        error = "Sources/Game.swift:12:8: error: invalid type в игре"
        payload = (error + "\n" + ("\x1b[31m" + "猫" * 4000 + "\n") * 80 + "summary").encode("utf-8") + b"\x80\n"
        report, log = self.retained_log(payload)
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "swift-build")
        self.assertEqual(code, 0, output)
        self.assertLessEqual(len(output.replace("\n", "\r\n").encode("utf-8")), 4096)
        preview = json.loads(output)
        self.assertIn(error, preview["lines"])
        self.assertEqual(Path(preview["log"]), log.resolve())
        self.assertTrue(preview["truncated"])
        self.assertEqual(log.read_bytes(), payload)

    def test_diagnostics_find_errors_after_whitespace_in_long_lines(self):
        error = "Sources/Game.swift:12:8: error: diagnostic after indentation"
        payload = (" " * 5000 + error + "\n").encode("utf-8")
        report, _ = self.retained_log(payload)
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "swift-build")
        self.assertEqual(code, 0, output)
        preview = json.loads(output)
        self.assertEqual(preview["lines"], [error])
        self.assertTrue(preview["truncated"])

    def test_diagnostics_fall_back_to_bounded_log_tail(self):
        payload = ("first line\n" + "actionable tail\n" * 10 + "ends normally\n").encode()
        report, _ = self.retained_log(payload, status="passed")
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "swift-build")
        self.assertEqual(code, 0, output)
        preview = json.loads(output)
        self.assertIn("ends normally", preview["lines"])
        self.assertTrue(preview["truncated"])

    def test_diagnostics_prioritize_swift_testing_issues_over_compiler_noise(self):
        issue = "× Test sceneLoads() recorded an issue at SceneTests.swift:32:9: Expectation failed: ready"
        payload = ("warning: package: swift-frontend " + "-target x " * 4000 + "\n" +
                   (issue + "\n") * 2 + "Test process finished.\n").encode("utf-8")
        report, _ = self.retained_log(payload, name="swift-tests", category="tests")
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "swift-tests")
        self.assertEqual(code, 0, output)
        self.assertEqual(json.loads(output)["lines"], [issue])

    def test_diagnostics_refuse_altered_or_external_log(self):
        report, log = self.retained_log(b"unchanged\n")
        log.write_bytes(b"altered\n")
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "swift-build")
        self.assertEqual(code, 2)
        self.assertIn("changed", output)
        record = json.loads(report.read_text())
        record["checks"][0]["log"] = str(self.root / "design.md")
        write_json(report, record)
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "swift-build")
        self.assertEqual(code, 2)
        self.assertIn("retained log", output)

    def test_diagnostics_exclude_security_log_output(self):
        report, _ = self.retained_log(b"fixture private text\n", name="secrets", category="security")
        code, output = self.cli("diagnostics", "--report", str(report), "--check", "secrets")
        self.assertEqual(code, 2)
        self.assertIn("security", output)
        self.assertNotIn("fixture private text", output)


if __name__ == "__main__":
    unittest.main()
