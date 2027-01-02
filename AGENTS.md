# AdaEngine Agent Guide

AdaEngine uses SwiftPM, Swift 6.2 language mode and SwiftLint. Read the nearest `AGENTS.md`
for the paths you change. [The knowledge index](.agents/knowledge/README.md) routes you to the
owning subsystem. Existing code establishes current behavior, and accepted designs establish
required behavior. Report conflicts.

## Contributor workflow

- Preserve unrelated work and record exact task-owned paths. Keep changes in the owning target.
  Avoid vendored sources unless the change requires them.
- Follow [the accepted contributor workflow](Documentation/Designs/contributor-workflow.md) and
  start features, improvements, and bugs through [Spec Kit](Documentation/SpecKit.md).
  A new capability is a feature. Extending an existing capability, such as adding SVG support to
  an importer, is an improvement. Ask the human when classification is uncertain.
- For features and improvements, use [feature flow](.agents/skills/adaengine-feature-flow/SKILL.md),
  `speckit-specify`, `speckit-clarify`, and [Enrich](.agents/skills/adaengine-enrich/SKILL.md).
  Present the English design in `specs/<id>-<slug>/spec.md` for explicit human approval before
  planning or implementation. Update durable designs when their contract changes. After approval,
  use the Spec Kit plan, checklist, tasks, analyze, implement, and converge stages before review.
  Fixes within the accepted contract use Spec Kit assess, fix, and test with Ada evidence.
- Use [AdaEngine development](.agents/skills/adaengine-development/SKILL.md) for engine/editor work
  and [Ada TDD](.agents/skills/adaengine-tdd/SKILL.md) for testable behavior. Add the nearest relevant
  tests and record meaningful Red → Green → Refactor. Infrastructure failures do not count as Red.
- Features ship a discoverable user article or substantial guide update. User-facing improvements
  update their guides, and internal-only improvements need a reviewed justification. Declare
  article, navigation, examples, and docs checks in Design/Plan. Author in the applicable DocC
  or user-guide sources, and complete the update before review. [User documentation rules](.agents/knowledge/user-documentation.md)
- Run `python script/check_contribution.py` before advancing stages. Install the pinned tools with
  `python -m pip install -r script/contribution-requirements.txt` in Python 3.11+.
  `preflight --task <id>` surfaces known Review blockers. A ready task still needs the complete
  `run --stage review` and `verify --stage done` evidence. Missing tools and platforms are blocked.
  Preserve coverage, tests, and truthful results. [Workflow commands](.agents/knowledge/workflow.md)
- Before closing a code task, obtain [independent Ada review](.agents/skills/adaengine-review/SKILL.md)
  in a separate subagent context. Resolve findings and repeat affected checks and review. Design
  ambiguities and deviations require the human.
- Hooks are installed explicitly and preserve existing hooks. Pre-push requires local checks and CI.
  Defer unavailable checks only through the validated workflow/job mapping in `.agents/validation.json`.
  Local failures and unmapped blockers stop publication. Publication reports and pending CI do not
  close tasks. Verify required hosted checks and branch rules separately. [Contributor validation](Documentation/ContributorValidation.md)

## Build, Lint, Test Commands

- Use `python ada_tool.py` from the root for toolchain, build, install, and launch operations.
  The installed compiler is pinned in `Tools/ada-toolchain.json`. Preserve the shared `.build`.
  On a Swift cache version mismatch, retry immediately with an isolated scratch path and reuse it.
  [CLI guide](Documentation/Tooling.md) · [Build, toolchain, lint, and docs commands](.agents/knowledge/validation.md#build-lint-and-test-commands)
- For shader, sprite renderer, or GPU changes, use the [SAGA GPU validation rules](.agents/knowledge/validation.md#gpu-validation-saga), including the
  required golden suites. Keep GPU suite execution serialized and use the benchmark for 3D performance.
- For package tests use Swift Testing (`@Suite`, `@Test`, `#expect`, `#require`). New tests under
  `Tests/` must use Swift Testing. [Swift engineering rules](.agents/knowledge/swift.md)

## Ada Studio Visual Design Rules

For Studio visual or interaction work, read the [Studio design rules](.agents/knowledge/studio-design.md),
[adaengine-studio-design](.agents/skills/adaengine-studio-design/SKILL.md), and
[ui-ux-pro-max](.agents/skills/ui-ux-pro-max/SKILL.md). Present a rendered proposal before production
implementation, use Studio's existing platform components, theme and fonts, and verify the rendered
states on affected platforms. Include visual evidence in the handoff and independent review.
Game-authored UI follows its own art direction unless asked to adopt Studio styling.
