# Spec Kit in the AdaEngine contributor workflow

Status — accepted by the user on 2026-12-01.

## Scope

Adopt GitHub Spec Kit as the standard contributor workflow for AdaEngine features,
improvements, and bug fixes. Support the full sequence in Codex chat and provide
resumable Specify workflows for terminal use. Documentation and routine maintenance
continue through the existing Ada validation entry point. The integration lives in
the AdaEngine repository and requires no compiler, Studio runtime, or release dependency.

The [accepted contributor workflow](contributor-workflow.md) governs the engineering
requirements. This proposal changes how contributors author work items and advance stages.
It retains explicit human approval, independent review, scoped validation, user documentation,
and the existing distinction between local evidence and hosted CI.

## Installation and ownership

- Start from [Spec Kit v1.4.5](https://github.com/github/spec-kit/releases/tag/v1.4.5),
  commit `6ba8beefff8d6408cadd62038e92d459093e33a8`. Use the official Codex integration,
  the Python script variant on Windows, macOS, and Linux, and the bundled `bug` extension.
  Keep the approved pin and upgrade procedure discoverable from the contributor guide.
- Commit the shared project configuration, skills, maintained templates, and Ada workflow definitions.
  Apply Ada changes using Spec Kit's project overrides and a repository-local preset where command
  behavior needs to change. Keep upstream-managed files reproducible from the pinned release.
  Replace upstream task guidance that makes tests optional or assumes commits during execution.
  Generated tasks follow Ada's TDD policy and the contributor's Git instructions.
  Verify expected skills and workflows during setup and upgrade. The initializer can return success
  even when an optional extension fails to install.
- Keep `.specify/memory/constitution.md` focused on Ada principles and links to the repository's
  source rules. Changes to the constitution that alter engineering requirements follow the
  existing approval process. Use `AGENTS.md` for mandatory agent instructions and
  `script/check_contribution.py` for validation decisions and evidence.
- Run setup and upgrade staging away from the contributor's current checkout. Inspect the resulting
  files before applying the integration to the repository. Track work-item documents in Git.
  Ignore active-feature pointers, run state, catalogs, machine-local options, and logs.
  Keep branch selection under the existing contributor workflow. Each concurrent work item uses an
  explicit feature directory or its own worktree. Check that the selected feature directory resolves
  inside the project's `specs/` directory before passing it to Spec Kit scripts.

## Features and improvements

| Stage | Spec Kit and Ada behavior |
| --- | --- |
| Intake and clarify | `speckit-specify` creates `specs/<id>-<slug>/spec.md`. `speckit-clarify` uses Ada's focused Enrich interview to settle ambiguity. The English spec records expected behavior, design decisions, acceptance criteria, platform and documentation plans, and the visual proposal for Studio UI changes. |
| Design approval | Present the actual spec to the human. Record the explicit decision against the spec's content hash using `approve-design`. A substantive edit reopens approval. A Studio UI proposal is part of the approval evidence. |
| Plan and tasks | Run `speckit-plan`, `speckit-checklist`, `speckit-tasks`, and `speckit-analyze`. Keep implementation steps, TDD slices, documentation paths, platform checks, and acceptance coverage in the work item's `plan.md` and `tasks.md`. Scale their depth to the change. |
| Implement | Check Ada's code-stage prerequisites before `speckit-implement` edits production sources. Register exact owned paths and documentation, use the Ada TDD runner, and run the applicable validation profile. Record any work outside the accepted contract as a proposed design change for human review. |
| Converge and review | Use `speckit-converge` to find gaps against the original spec. Route implementation gaps through validation again. Send the final diff and fresh evidence to an independent reviewer, record the verdict, and run `verify --stage done`. |

The spec is the approval document for new Spec Kit work. It holds the proposed design decisions
that the human is approving. Publish the resulting lasting subsystem contract in the existing
`Documentation/Designs/` or ADR when it changes. Existing accepted designs and active tasks
continue to be valid. The new flow needs no bulk migration of historical design and plan files.
Apply the current English-language check to Spec Kit design documents as well.

In chat, running individual `$speckit-*` skills follows the same Ada gates. In the terminal,
the Ada feature workflow pauses with the artifact path before planning. An explicit human
decision resumes the workflow. A non-interactive draft can be clarified in chat while the run
is paused. The workflow binds the human's decision to the spec revision they reviewed and
checks for a stale revision when resuming. Planning proceeds after that decision and does not
require a second approval unless the contributor asks for one. The review stage can resume
after a separate reviewer submits valid evidence for the current snapshot. A session that
cannot obtain an independent review stops at Review. Completing a Specify run establishes
completion only when the Ada Done check succeeds.

## Bug fixes and maintenance

Use the bundled `speckit-bug-assess`, `speckit-bug-fix`, and `speckit-bug-test` skills for bugs
within an existing contract. The Ada bug workflow records the reported behavior and reproduction,
the scoped fix, and verification of the original report. Run the existing TDD and review gates.
If the assessment requires changing the contract, route the work through feature or improvement
approval. Bug fixes keep the current shorter workflow. The diagnosis and fix preserve links to
their evidence without requiring a permanent feature spec or implementation plan.

## Contributor documentation

Add an English guide at `Documentation/SpecKit.md`, linked from `CONTRIBUTING.md` and
[Contributor Validation Operations](../ContributorValidation.md). Show pinned setup,
a runnable work item from intake to review, approval and resume, bug fixes, per-task worktree
usage, and the contributor's role in review. Update the agent entry points and workflow command
guide to match. Verify links, run the examples against the pinned tools, and record actual
host coverage in review.

## Acceptance criteria

1. A fresh checkout can discover Codex skills and run the specified setup on Windows, macOS,
   and Linux. Repeating setup or upgrading in staging preserves Ada overrides and existing specs.
2. A feature pilot produces the spec, plan, tasks, documentation declaration, and review evidence
   through the normal entry points. Both chat and terminal routes enforce the design decision.
   Missing approval, rejection, or a stale approval stops the run before planning or implementation
   as applicable. A rejected or unavailable independent review blocks Done.
3. A bug pilot follows assess, fix, and test through the existing Ada evidence pipeline. A change
   to an accepted contract routes to design approval. Routine maintenance still works with the
   existing contributor command.
4. Two work items in flight resolve their own paths. Invalid paths fail without writing outside
   the work-item directory. Local run state and reports stay out of version control.
5. The same runner still governs TDD evidence, documentation, platform checks, and completion.
   Check its bridge with focused behavior tests and exercise the workflows in disposable
   checkouts before independent review. Explicitly record any host checks that could not run.
   Existing Git hooks and CI retain the established validation policy.

## Alternatives considered

The bundled SDD workflow supplies specification and plan approval and ends at implementation.
Ada needs a single design decision and a verified independent review after implementation, so its
resumable workflow uses project-owned definitions. Maintaining a Spec Kit fork would put package
upgrades and agent integrations under Ada ownership. Project customization keeps those upstream.

## Upstream references

- [Adopting Spec Kit in an existing project](https://github.github.io/spec-kit/how-to/existing-projects.html)
- [Codex CLI integration](https://github.github.io/spec-kit/integrations/codex.html)
- [Spec Kit workflows](https://github.github.io/spec-kit/workflows/overview.html)
- [Bug fixing quickstart](https://github.github.io/spec-kit/guides/bugfix.html)
