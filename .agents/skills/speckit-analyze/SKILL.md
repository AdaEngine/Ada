---
name: speckit-analyze
description: Analyze the approved AdaEngine specification, plan, and tasks for inconsistencies
  and coverage gaps
compatibility: Requires spec-kit project structure with .specify/ directory
metadata:
  author: github-spec-kit
  source: preset:adaengine
  version: 1.0.0
---

# Speckit Analyze Skill

## AdaEngine analysis evidence

Run `python script/check_contribution.py spec-kit analysis-inputs` first. Stop on failure
and retain the returned SHA-256 for the input revision. Run
`python .specify/scripts/python/check_prerequisites.py --json --require-spec --require-tasks --include-tasks`
and read `spec.md`, `plan.md`, `tasks.md`, the requirements checklists, and the Ada constitution.
Read data models and contracts when they describe behavior touched by the implementation.

Use the approved spec as the reference. Trace each requirement and acceptance scenario to its plan,
implementation task, and observable evidence. Confirm that relevant constraints, ownership, platform
checks, user documentation, and Red/Green evidence have corresponding tasks. Inspect duplicates,
ambiguities, underspecification, requirement conflicts, and mismatches with the constitution.
Find any requirement without coverage and any task that expands approved behavior. Verify that
checklists cover the requirements they claim to cover. Cite precise artifact locations.

Write a concise findings table and coverage summary in `analysis.md` next to `spec.md`. Give each
finding a stable ID, category, severity, source locations, and proposed resolution. Constraints and
approval conflicts, uncovered acceptance criteria, and missing validation that prevents correct
implementation block Code. Note missing evidence and limits even when no findings remain.

Include exactly one standalone status line. Use `- **Result**: ready` when implementation can
proceed or `- **Result**: blocked` when material findings remain. This report is the only file this
skill writes. Return required contract changes to the human. After the decisions or artifacts are
updated, repeat the analysis.

When the report is ready, run `python script/check_contribution.py spec-kit record-analysis
--inputs-sha256 <hash from analysis-inputs>` as one command to bind it to the inspected artifact
revision. If it changed during analysis, read the current files and repeat the analysis.

## Context

$ARGUMENTS
