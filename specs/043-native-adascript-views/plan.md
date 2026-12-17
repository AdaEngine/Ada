# Implementation Plan · Native AdaScript views

## Context and scope

Approved 043 improvement. Swift 6.2 language mode. Windows, macOS, browser WASM and shared portable code. Use the existing parser and Swift Testing. Retain the disabled public activation gates until integrated acceptance and a successor to ADR-0016. No Studio shell redesign.

## Design and verification

1. **Language (FR-01–02)** Parse source-located struct signatures, typed builder slots and bodies. Resolve nested loops, keys, conditions and calls from a target manifest. Exercise valid and invalid fixtures before activation.
2. **Linking (FR-05)** Derive signature and factory adapters together. Validate capabilities and resolve numeric slots once per generation. Test custom generic Swift containers, modifiers and rejected versions.
3. **Composition (FR-03–04)** Preserve lexical captures and placement identity. Materialize native children with normal environment and state reconciliation. Schedule lazy row evaluations outside layout. Check repeated children, branches, deletion, scroll and reload.
4. **Gameplay (FR-06–07)** Integrate detached ECS inputs, queued actions, document interop, scoped registration and overlays in desktop and WASM. Match Preview, diagnostics, authoring and exports. Verify fonts, input and captures on actual hosts.
5. **Delivery** Verify examples and navigation in Sources/AdaScripting/AdaScripting.docc/NativeGameUI.md and AdaScripting.md and StudioAdaScriptGameplayRecipes.md. Run contribution profiles, DocC, targeted suites, browser and native checks, convergence and independent review. Require real Red, Green and Refactor evidence for each behavior.

