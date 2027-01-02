# Developing AdaEngine with Spec Kit

Use Spec Kit for features, improvements, and fixes within an existing contract. The
[Ada contributor workflow](Designs/contributor-workflow.md) defines the approval and engineering gates.
Routine maintenance can use [Contributor Validation](ContributorValidation.md) directly.

## Set up

Install Git, [uv](https://docs.astral.sh/uv/), [Codex](https://github.com/openai/codex), and the
[Ada validation tools](ContributorValidation.md#local-installation). In a fresh AdaEngine checkout,
the project files and Codex skills are already present. Install the pinned CLI and inspect the setup.
On macOS and Linux, activate the Ada validation virtual environment so `python` is on `PATH`.

```text
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git@v1.4.5
specify version
specify extension list
specify preset list
specify workflow list
```

Expect Spec Kit 1.4.5, the `bug` extension, the `adaengine` preset, and the `ada-feature` and
`ada-bug` workflows. Reopen Codex in the AdaEngine root if it has not discovered the skills yet.
Use a topic worktree per simultaneous implementation. Give each work item its own directory.
Spec Kit uses an explicit feature directory or the local `.specify/feature.json` pointer.
Switching Git branches alone does not switch that pointer. Task evidence and workflow runs are
local to a checkout. Resume in the same checkout with the same validation environment.

## Features and improvements in Codex

1. Start with `$speckit-specify` and a description such as “Make the contributor CLI show an actionable error for an empty task list.” The skill creates the work item, registers Ada evidence, and drafts its English `spec.md`. Use `$speckit-clarify` to settle remaining decisions. For Studio UI, include the rendered visual proposal.
2. Read the spec and its revision. `spec-kit check-design` validates the draft and `spec-kit draft` prints its path and SHA-256. Explicitly approve that revision before any plan is created. For an example item `specs/001-empty-task-list`, record the actual approval as shown below. This record refers to the human decision and is a local attestation.
3. Use `$speckit-plan`, `$speckit-checklist`, `$speckit-tasks`, and `$speckit-analyze`. The analysis skill records which spec, plan, and task revisions were inspected. Resolve blocking findings and repeat analysis if those artifacts change before implementation. Declare user documentation and exact source/test paths with the [existing runner commands](../.agents/knowledge/workflow.md).
4. Use `$speckit-implement` to write the change using Ada TDD, then `$speckit-converge` to check the design against the implementation. Fix remaining gaps and rerun validation. Material design changes return to step 2.
5. Run `python script/check_contribution.py spec-kit review --item specs/001-empty-task-list`. Give a separate reviewer the approved spec, plan, tasks, final diff, and fresh evidence. Import the verdict with `record-review`. Close with `python script/check_contribution.py spec-kit done --item specs/001-empty-task-list`.

```text
python script/check_contribution.py spec-kit check-design --item specs/001-empty-task-list
python script/check_contribution.py spec-kit draft --item specs/001-empty-task-list
python script/check_contribution.py approve-design --task 001-empty-task-list --source "Explicit approval of the reviewed spec" --design-sha256 <reviewed-sha256>
```

Replace the placeholder with the revision the human saw and the example source with the actual
approval reference. Use the same `--item` to inspect another work item. After a substantive edit,
show the new spec and hash to the human and record the new decision. Durable subsystem designs
and ADRs continue to describe accepted behavior. Existing in-flight tasks may finish with their
current design and runner state.

## Resume a terminal workflow

Set `SPECIFY_FEATURE_DIRECTORY` before starting or resuming a feature workflow. The following
example uses PowerShell. On Bash or Zsh, use `export SPECIFY_FEATURE_DIRECTORY=specs/001-empty-task-list`.
Run the commands in the repository root with the Ada validation Python activated.
Workflow steps use `codex exec`. If your Codex CLI defaults to read-only, set
`SPECKIT_INTEGRATION_CODEX_EXTRA_ARGS` to `--sandbox workspace-write` for this checkout.

```powershell
$env:SPECIFY_FEATURE_DIRECTORY = 'specs/001-empty-task-list'
$env:SPECKIT_INTEGRATION_CODEX_EXTRA_ARGS = '--sandbox workspace-write'
specify workflow run ada-feature --input item=specs/001-empty-task-list --input 'request=Show an actionable error for an empty task list'
```

Use `--input kind=improvement` for changes to an existing capability. The workflow drafts and validates
the spec, then asks for the human's design decision. If it pauses, use the displayed run ID.
Clarify the draft in Codex as needed, then record approval of the reviewed revision using the
commands above. At an interactive gate, enter the decision after recording it. For a paused run:

```text
specify workflow status <run-id>
specify workflow resume <run-id> --input design_decision=approve
```

After implementation and validation, the independent-review gate waits for a separate reviewer.
Once the reviewer approves the current snapshot and `record-review` succeeds, continue at the
prompt or run `specify workflow resume <run-id> --input review_decision=continue`. The final step
checks the Ada Done evidence. A failed gate or check identifies what is missing. Fix scoped findings
with the relevant Codex skill, rerun the affected checks and review, and resume the same run.
For runtime, platform, or dependency checks that need explicit adapters, use the commands in
[Contributor Validation](ContributorValidation.md) to create the full review report before resuming.
Use [Review preflight and log diagnostics](ContributorValidation.md#review-preflight-and-log-diagnostics)
to find missing prerequisites early and inspect retained failures within a fixed output budget.

## Fix a bug

Use `$speckit-bug-assess`, `$speckit-bug-fix`, and `$speckit-bug-test` with the same `slug=` in Codex,
or use the terminal workflow:

```text
specify workflow run ada-bug --input slug=empty-task-error --input "report=Running with no tasks reports a generic failure. Reproduce with an empty task list and verify the actionable error."
```

The assessment, fix, and verification live under `.specify/bugs/empty-task-error/`. The Ada runner
task is `bug-empty-task-error`. Register exact source/test scope, capture Red on the reproduction,
and record Green and Refactor. Repair requires an assessment classified `in-contract`.
The final bug evidence must verify the original reproduction. For
review and Done, use `--item .specify/bugs/empty-task-error`. If the assessment identifies a needed
contract change, bring it to the feature or improvement design workflow before changing behavior.

## Maintain or upgrade the integration

The upstream pin is [v1.4.5](https://github.com/github/spec-kit/releases/tag/v1.4.5), commit
`6ba8beefff8d6408cadd62038e92d459093e33a8`. The shared runtime configuration, helpers, templates,
and delivered skills use that release and its `bug` v1.0.2 extension. The Ada preset is maintained
at `.specify/presets/adaengine/`. Spec Kit materializes that preset into `.agents/skills/speckit-*`.

Refresh in a disposable Git repository without an existing Spec Kit installation, using the pinned CLI. Run
`specify init --here --force --non-interactive --integration codex --script py`, then
`specify extension add bug`. Inspect `specify extension list` and the generated bug skills.
Copy the maintained preset to a staging directory outside `.specify/presets/adaengine/` and use
`specify preset add --dev <staged-preset>`. Install the Ada workflows from staged copies using
`specify workflow add <staged-workflow-directory>` and remove the stock `speckit` workflow from that
disposable checkout. Transfer reviewed project files, preserving the Ada constitution, template
overrides, and existing `specs/` and bug records. For v1.4.5, the Python helper `common.py` adds
`from None` to `raise SystemExit(1)` in `resolve_specify_init_dir`'s handled `OSError` path to
meet Ada's lint rules. Check this compatibility edit when refreshing the helper.
Review configuration and validate the printed versions and command artifacts before publishing
an upgrade. Work-item state, caches, and scaffold-generated installation checksum manifests are local.
