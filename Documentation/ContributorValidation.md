# Contributor Validation Operations

Start with [the contributor workflow](Designs/contributor-workflow.md),
[the command guide](../.agents/knowledge/workflow.md), and [validation guidance](../.agents/knowledge/validation.md).
Use [the Spec Kit contributor guide](SpecKit.md) for authoring specs, plans, tasks, and bug reports
and for running or resuming the Ada workflows.

## Local Installation

Create a virtual environment, install `script/contribution-requirements.txt`, and run the entry point
with that interpreter. `install-hooks` opts into repository-local hooks and preserves existing hooks.
No global Git configuration is changed, and the runner never installs tools implicitly.

Pre-push runs local checks and retains mandatory CI obligations. `plan --publication --base origin/main`
shows its selection; `check --publication` executes the same publication profile without pushing.
An unavailable local check is deferred only if `.agents/validation.json` maps it to a real push/PR
workflow job. The report prints `DEFERRED` and the required CI job, never `PASSED` or `not_applicable`.
Real local failures, secret findings and missing unmapped prerequisites still stop the push.
The original Git LFS hook receives its original arguments/stdin after successful local gating.

Publication evidence cannot close a task: complete review/Done validation still requires native,
runtime and dependency evidence. Delegation does not provision a missing CI adapter or configure
server rules; a CI job without its required command remains blocked until it is configured.
CI outcomes must be checked after publication. The one-time bootstrap bypass is not persisted.

For a new remote branch, the hook checks changes from the merge base with
`pre_push.base_ref` (`refs/remotes/origin/main` by default). Without that ref or a common
ancestor, it checks all tracked files. Existing remote branches use their outgoing Git diff.

Existing hooks are saved as `<hook>.ada-original`. To uninstall, inspect the generated marker,
restore that hook from its saved original, or remove only the generated hook if no original existed.
Never remove unrelated hooks. A backup conflict requires manual reconciliation before installation.

## CI and Required Checks

User-facing documentation delivery is required by the workflow below and reviewed before task completion.

The `Contributor validation` workflow tests orchestration on Windows, macOS, Linux, and the minimum
Python version. Its quality job selects checks from actual changed paths and runs the same orchestrator.
The aggregate status is **Contributor gate**. Existing Swift macOS/Windows workflows remain in place.

After pushing and confirming the workflows, a repository administrator must configure the main/develop
branch ruleset to require **Contributor gate** and the applicable existing Swift test statuses before merge.
Check the exact status names produced by the hosted jobs. Keep required checks stable; do not use
path-filtered workflow triggers that leave a required status permanently absent.

Changing a workflow file locally does not enable required checks. Record hosted run URLs and the confirmed
server rule before claiming complete rollout. This checkout does not authenticate that server setting.

## Profiles Requiring Additional Environments

Shared/platform changes, runtime-sensitive behavior, and unsupported dependency manifests may need
explicit validation recipes. The runner reports these as blocked until a meaningful command is supplied.
The default CI job must remain non-successful when it lacks required platform, browser, Cloud-panel,
or advisory evidence. A missing prerequisite is not an exemption.

Add maintained recipes to the project configuration/CI when their environment becomes available;
use real existing platform scripts and dedicated hardware/CI runners. Do not substitute `echo`, a
different OS, cached shader output, or compilation alone for the required behavior.
Review recipe changes like production code. A wrapper that imports remote results must validate the
run revision, required jobs, outcome, and trusted origin; a caller-provided success string is insufficient.

## Review Preflight and Log Diagnostics

Run preflight before starting a full task Review. Use the same task and recipe arguments for both commands.
For a change to runtime-log handling, the existing WebUI runtime-log tests can be a scoped recipe:

```text
python script/check_contribution.py preflight --task web-fix --runtime-command '["node","--test","Editor/WebUI/test/runtime-logs.test.mjs"]'
python script/check_contribution.py run --stage review --task web-fix --runtime-command '["node","--test","Editor/WebUI/test/runtime-logs.test.mjs"]'
```

Use the actual task ID and runtime entry point for the change. Browser and device validation still
require exercising the affected host. Omit recipe arguments for profiles
that already have their required commands. Pass argv JSON with your shell's quoting rules.
Preflight lists the inventory and known blockers from the complete Review profile without starting
checks or creating a validation report. Full task Review and `spec-kit review` also stop before
execution when a prerequisite is known to be missing. Exit status `2` means blocked. A ready preflight
leaves compiler, device, recipe, and test outcomes to the original checks. The complete Review report,
applicable CI, and independent approval still govern Done. The stateless `check`, quick checks, and
publication hooks keep their existing execution and reporting behavior.

Use the `Report` path printed by Review and the individual check ID to inspect diagnostics:

```text
python script/check_contribution.py diagnostics --report .build-tools/contribution/tasks/web-fix/report.json --check web-tests
```

The JSON response includes the check status, retained log path, selected diagnostic lines and a
truncation flag. The preview has a 4 KiB UTF-8 output budget. It prioritizes errors and warnings, with
a small tail when no diagnostic matches. Open the full log for deeper analysis. The raw log and its
digest remain the verification evidence. The preview requires the matching retained log beside the
selected report, checks its digest, and excludes security logs.

## Delivering User Documentation

Every new feature ships a user-facing article or a substantial update of its relevant guide in the
same change. Describe how to enable/use the capability, a working example, actual platform/backend
support, limitations and material performance costs. Update navigation so users can find it.
For example, a ray tracing feature needs an article covering activation, supported backends and fallbacks.
Do not substitute design/ADR files, a changelog entry or agent knowledge for the user guide.

Declare planned authoring and navigation paths before implementation:

```text
python script/check_contribution.py documentation --task rendering-feature --articles Sources/AdaRender/AdaRender.docc/RayTracing.md --navigation Sources/AdaRender/AdaRender.docc/AdaRender.md
```

The example names a future task; it does not claim ray tracing is currently implemented. Use actual
catalogs and verified APIs. `docs/` is generated output, so edit authored DocC/user-guide sources instead.
The runner checks delivery before Review/Done and requires explicit documentation confirmation in the
independent approval. The reviewer checks meaning, examples and discoverability, not just file existence.

Improvements affecting user behavior update the relevant guide. An internal-only improvement may use
`documentation --task <id> --internal-only-reason "Public behavior is unchanged; explain why"`.
This exception is reviewer-visible and cannot be used for a new feature.
Run the relevant docs/example/offline checks; the existing docs workflow builds DocC on its supported host.

## Trust and Reports

Local task/approval/review JSON files are operational attestations. They do not independently prove
human identity, independent context, historical TDD ordering, or arbitrary remote job results.
Use the actual conversation/PR approval and separate reviewer context as evidence, and keep those
limitations visible in review. Referenced logs and snapshots are checked for freshness and completeness.
