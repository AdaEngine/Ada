"""Connect Spec Kit work-item artifacts to Ada's contribution evidence."""

import json
import os
from pathlib import Path
import re

from . import workflow
from .repository import changed_files, document_hash, safe_path


def item_path(root, value):
    path = Path(value)
    if path.is_absolute():
        if not path.is_relative_to(root):
            raise ValueError("Spec Kit work item is outside the repository")
        path = path.relative_to(root)
    name = path.as_posix()
    if not re.fullmatch(r"(?:specs/[0-9]+-[a-z0-9-]+|\.specify/bugs/[a-z][a-z0-9-]*)", name):
        raise ValueError("Use specs/<id>-<slug> or .specify/bugs/<slug> for the work item")
    candidate = safe_path(root, name)
    if candidate.is_symlink() or candidate.resolve() != candidate:
        raise ValueError("Spec Kit work item cannot use a symlink or junction")
    return candidate


def validate_tree(path):
    for child in path.iterdir():
        if child.is_symlink() or child.resolve() != child:
            raise ValueError("Spec Kit work item contains a symlink or junction: " + child.name)
        if child.is_dir():
            validate_tree(child)


def selected_item(root, explicit):
    init_root = os.environ.get("SPECIFY_INIT_DIR")
    if init_root and Path(init_root).resolve() != root:
        raise ValueError("SPECIFY_INIT_DIR selects a different repository")
    feature = os.environ.get("SPECIFY_FEATURE_DIRECTORY")
    workflow_item = os.environ.get("ADA_SPEC_ITEM")
    value = explicit or workflow_item or feature
    pointer = root / ".specify/feature.json"
    if pointer.is_symlink() or pointer.resolve() != pointer:
        raise ValueError("Spec Kit feature pointer cannot use a symlink or junction")
    if not value:
        if pointer.is_file():
            value = json.loads(pointer.read_text(encoding="utf-8-sig")).get("feature_directory")
    if not isinstance(value, str) or not value:
        raise ValueError("Select a Spec Kit work item with --item or SPECIFY_FEATURE_DIRECTORY")
    item = item_path(root, value)
    if workflow_item and item.parent.name == "specs" and not feature:
        raise ValueError("Set SPECIFY_FEATURE_DIRECTORY to the workflow item before running or resuming")
    if item.parent.name == "specs" and feature and item_path(root, feature) != item:
        raise ValueError("SPECIFY_FEATURE_DIRECTORY selects a different work item")
    if item.exists():
        validate_tree(item)
    return item


def artifact(root, path, required=True):
    name = path.relative_to(root).as_posix()
    if safe_path(root, name).resolve() != path:
        raise ValueError("Spec Kit artifact cannot use a symlink or junction: " + name)
    if required and (not path.is_file() or not path.read_text(encoding="utf-8-sig").strip()):
        raise ValueError("Create the required Spec Kit artifact " + name)
    return name


def report_has_result(root, path, expected):
    report = root / artifact(root, path)
    status_lines = re.findall(r"(?im)^[ \t]*-[ \t]+\*\*Result\*\*:[ \t]*([^\r\n]*)$",
                              report.read_text(encoding="utf-8-sig"))
    return [status.strip().casefold() for status in status_lines] == [expected]


def start(root, task, kind, design, plan, primary):
    if (workflow.task_directory(root, task) / "task.json").exists():
        state = workflow.load_task(root, task)
        if (state["kind"], state["design"], state["plan"]) != (kind, design, plan):
            raise ValueError("This ID is already registered for a different task")
    else:
        workflow.initialize(root, task, kind, [primary], design, plan)


def sync_scope(root, task, state, item):
    prefix = item.relative_to(root).as_posix() + "/"
    names = {artifact(root, root / name, required=False) for name in changed_files(root, state["base_revision"])
             if name.startswith(prefix)}
    if not names.issubset(state["paths"]):
        state["paths"] = sorted(set(state["paths"]) | names)
        workflow.save_task(root, task, state)


def analysis_gate(root, task, state, item, files, args):
    inputs = workflow.evidence_hash({name: document_hash(root, name) for name in files})
    if args.action == "analysis-inputs":
        print(inputs)
        return
    report = item / "analysis.md"
    if not report_has_result(root, report, "ready"):
        raise ValueError("Resolve blocking Spec Kit analysis findings before implementation")
    evidence = {"inputs": inputs, "report": document_hash(root, report.relative_to(root).as_posix())}
    if args.action == "record-analysis":
        if args.inputs_sha256 != inputs:
            raise ValueError("The specification, plan, or tasks changed during analysis")
        state["spec_kit_analysis"] = evidence
        workflow.save_task(root, task, state)
    elif state.get("spec_kit_analysis") != evidence:
        raise ValueError("Spec Kit analysis is stale or unrecorded. Analyze the current spec, plan, and tasks")


def dispatch(root, args, run_cli):
    item = selected_item(root, args.item)
    if args.action == "path":
        print(item.relative_to(root).as_posix())
        return 0
    bug = item.parent.name == "bugs"
    task = "bug-" + item.name if bug else item.name
    primary = artifact(root, item / ("assessment.md" if bug else "spec.md"), required=False)
    design = None if bug else primary
    plan = None if bug else artifact(root, item / "plan.md", required=False)
    if args.action == "start":
        kind = args.kind or os.environ.get("ADA_SPEC_KIND")
        expected_kinds = ("bug",) if bug else ("feature", "improvement")
        if kind not in expected_kinds:
            raise ValueError("Use --kind bug for .specify/bugs/ or --kind feature/improvement for specs/")
        start(root, task, kind, design, plan, primary)
        print(json.dumps({"task": task, "item": item.relative_to(root).as_posix(), "slug": item.name}) if args.json else task)
        return 0

    state = workflow.load_task(root, task)
    if (state["design"], state["plan"]) != (design, plan) or (state["kind"] == "bug") != bug:
        raise ValueError("Task state belongs to a different work item")
    artifact(root, root / primary)
    sync_scope(root, task, state, item)
    workflow.check_scope(root, state)

    if args.action == "draft":
        print(primary)
        if design:
            print("SHA-256 " + document_hash(root, design))
        return 0
    if args.action == "plan":
        workflow.require_design_approval(root, state)
        return 0
    if bug and args.action in ("analysis-inputs", "record-analysis"):
        raise ValueError("Bug fixes use their assessment and reproduction instead of feature analysis")
    if bug and args.action in ("code", "review", "done"):
        if not report_has_result(root, root / primary, "in-contract"):
            raise ValueError("Repair requires a supported defect within the existing contract. Route a contract change through design approval.")
    if not bug and args.action in ("check-plan", "analysis-inputs", "record-analysis", "code", "review", "done"):
        workflow.require_design_approval(root, state)
        plan = artifact(root, item / "plan.md")
        tasks = artifact(root, item / "tasks.md")
        if args.action in ("analysis-inputs", "record-analysis", "code"):
            analysis_gate(root, task, state, item, [primary, plan, tasks], args)
            if args.action != "code":
                return 0
        if args.action in ("review", "done") and re.search(r"(?m)^\s*-\s+\[ \]\s+T\d+\b", (root / tasks).read_text(encoding="utf-8-sig")):
            raise ValueError("Complete the remaining Spec Kit implementation tasks before review")
    if args.action == "code":
        workflow.gate(root, state, "code")
        return 0
    if bug and args.action in ("review", "done"):
        artifact(root, item / "fix.md")
        if not report_has_result(root, item / "test.md", "verified"):
            raise ValueError("The Spec Kit bug test must verify the original reproduction")
    if args.action == "done":
        return run_cli(["--root", str(root), "verify", "--task", task, "--stage", "done"])
    stage = args.action.removeprefix("check-")
    if bug and stage == "plan":
        raise ValueError("Bug fixes use their assessment and reproduction instead of a feature plan")
    if stage == "review":
        try:
            workflow.verify(root, task, "review")
        except ValueError:
            pass
        else:
            print("Reusing current Ada review validation")
            return 0
    return run_cli(["--root", str(root), "run", "--task", task, "--stage", stage])
