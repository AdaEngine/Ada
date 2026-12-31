# Implementation plan for AdaScript system plugins

**Work item** `096-adascript-system-plugins` · **Branch** `codex/playground-adaai-reliability` · 2026-12-31 · [Approved design](spec.md)

## Summary

Extend the existing desktop editor tool context to API 5. Compile and inspect a source or signed package without executing it. Bind its declared resources to a reviewed local grant. Stage asynchronous work in successful callbacks, retire jobs with the VM and keep provider logic in independent AdaScript packages. Prove the boundary using Model Notes, a supervised CLI, a native memory adapter and desktop dictation on the same host build.

## Technical context

SwiftPM, Swift 6.2 language mode with the pinned toolchain, Swift Testing, Foundation, Gravity and existing Studio signing, networking and UI code. Keep OS-specific file, socket and subprocess primitives behind desktop boundaries. A versioned C interface separates adapters from a supervised native helper. Python builds examples and fixtures. The existing Rust worker continues offline recognition. Store local decisions outside the project. Preserve source ZIP and signed archive limits, restricted VM budgets, bounded queues and the speech timing criteria in SC-05.

Windows x64 and Linux x64 cover all stories. macOS covers source tools, files, local programs, networking and explicit refusal of signed extensions. Gameplay, generators, mobile and web acquire no additional authority. Existing APIs 1–4, signed protocol 4 and iPad dictation retain their contracts.

## Constitution check

Before research, the human approved the English design and two rendered proposals at revision `f4b572c5`. The existing editor, VM and authorization boundaries were inspected. No contributor rule change is needed.

After design, [research](research.md), [ownership](data-model.md), [the interface](contracts/services.md) and [validation scenarios](quickstart.md) preserve those boundaries. Use the existing runner, Swift Testing, behavior-first slices, visual checks and independent review. Separate unverified platform evidence from validated outcomes. Do not publish, access private keys or change shared caches to recover disk space.

## Project structure

- `Sources/AdaScriptCompilerCore/` and `Editor/Sources/GravityLanguageCore/` own the shared operation catalog, diagnostics, hover and completion. `Sources/AdaScripting/` owns restricted activation, bounded values, transactions and event delivery.
- `Editor/Sources/AdaEditor/StudioTools/` owns discovery, consent, runtime dispatch, signed inventory, transport and retirement. `Editor/Package.swift` isolates desktop primitives in `Editor/Sources/CStudioSystem/`. Keep capture and draft insertion in `Editor/Sources/AdaEditor/Agent/`. Use existing theme and localized controls.
- `Editor/Documentation/Examples/StudioTools/` contains installable source examples, fixtures and the native example. Independent `AdaEngine/TinyASR-Plugin` owns the new provider. `AdaAgentPlugin/plugins/ada-studio/skills/` owns author guidance. Studio consumes bundled copies.
- `specs/096-adascript-system-plugins/` holds the design, research, data model, contracts, quickstart, checklists, tasks, analysis and results. Add a durable decision under `Documentation/ArchitectureDecisions/`.

## AdaEngine validation

Register every exact file with `scope --task 096-adascript-system-plugins --files` before modification. The runner's file inventory is authoritative. Begin with `Tests/AdaScriptingTests/SystemPluginRuntimeTests.swift`, `Sources/AdaScripting/AdaScriptCommunityPolicy.swift` and `Sources/AdaScripting/AdaScriptToolRuntime.swift`. Expand per task. Preserve concurrent changes through an isolated snapshot. Track independent repository changes separately.

1. Run behavioral Red, Green and Refactor on the same test and command. Start with a restricted VM loading real AdaScript. Exercise the compiler and editor host through `swift test --filter SystemPlugin` and `swift test --package-path Editor --filter SystemPlugin`. Where a full build cannot fit, link the same Swift Testing sources against newly compiled owning modules and cached dependencies in an isolated directory and identify that evidence as focused.
2. Run the existing Swift, editor, Python and documentation profiles as applicable. Run nearest compatibility suites, `python ada_tool.py build studio --debug` and [the platform checklist](quickstart.md). Check unchanged Studio digests, handle destruction, denial counters, ten cancellation cycles, split messages, display states and live recordings independently.
3. Add `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSystemPlugins.md` and update `StudioTools.md` and `StudioAgentInterface.md` there. Update `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md` and `Documentation/DocCTheme/guides.json`. Verify an installed Model Notes example. Build DocC, run `python scripts/check-docc-guides.py`, regenerate via `python Editor/scripts/update-offline-documentation.py` and repeat with `--check`. Verify skill metadata, sync and CLI discovery.
4. Record active blockers using `python script/check_contribution.py preflight --task 096-adascript-system-plugins`. Run convergence, full `run --stage review` and a separate Ada review with the approved revision, scoped diff, evidence, UI captures, compatibility risks and gaps. Resolve findings, repeat affected checks and request `verify --stage done`. Never infer approval or platform success from a partial build.
