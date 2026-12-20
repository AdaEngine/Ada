# Implementation Plan for portable AdaScript checks

## Summary

Implement the approved spec da8b8383670885fc69cf8031edb1500ea91b3011c3a675371262eb552d27ede6. Use the existing compiler lexer and module graph for static contracts, a shared presentation layer for draft tools and the settings preview from this folder. Never inject executable assertions.

## Technical Context

Swift 6.2, Swift Testing, AdaUI, the DOM browser shell, WASM and the existing provider protocol. Validate on Windows, macOS, iOS and in the browser. Hosted compatibility depends on the separate server. Preserve legacy schemas.

## Constitution Check

Keep the approved setting independent from type checking. Retain the previous authoring changes in the active checkout. Isolate runner evidence from concurrent work. Use production-path tests and separate review.

## Project Structure

1. CompilerCore and AdaScripting own effect and condition analysis, diagnostics and erasure. Start with a negative call in native source preparation. Validate guard reasoning, imported helpers, unsupported inputs, overrides and parity with ordinary executable code.
2. ProjectSystem, editor builders, language service and the web player own effective policy. The three settings surfaces use the approved preview, localized help, platform navigation and existing save rules.
3. Reuse shared read-only draft data across editor agents, mobile buffers and the WASM bridge. Revalidate revisions and respect capability, provider and payload limits.
4. Update host guidance and ada-coding, the Gravity LSP cross-link, agent catalog export and documentation.

## AdaEngine Validation

Run compiler, native and editor tests, browser tests/build/localization, the four damage examples, scope and contributor gates. Verify previews and production UI separately, including keyboard, touch and localized sizes. Check AdaScriptLanguage and AdaScriptAnnotations via AdaScripting.md. Check StudioAgentInterface, StudioMobileAgentTools and StudioWeb via AdaEngine.md. Validate DocC, offline and browser resources, actual mobile and hosted discovery, release equivalence and model requests where available. Record unverified environments, convergence and independent review.
