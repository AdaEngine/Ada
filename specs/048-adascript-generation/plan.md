# Implementation Plan for AdaScript authoring

## Summary

Keep the existing project file tools and add read-only context and draft checks on desktop. Reduce repeated schema processing during script loading. Preserve compatibility with individual schema consumers.

## Technical Context

Swift 6.2 language mode. AdaScriptCompilerCore owns deterministic value results and bounded per-file work. AdaScripting stays serialized. Desktop Studio on Windows and macOS owns authorized roots, live buffers and revision checks. No new dependencies, runtime execution during analysis, UI changes or changes to mobile and web contracts.

## Constitution Check

Approved spec 74dd49d60dd7c11be18ea3cd0d98a0a331d3efcc9c34369058dfe4b968f67b23. Preserve the active checkout and use an isolated copy for contributor evidence. Require Swift Testing, real files, release comparisons and independent review. Missing platform and model checks remain outstanding.

## Project Structure

1. Compiler and runtime (FR-006, FR-007). Collect the existing parser outputs once per module, validate schema IDs, aliases and commands in the same order. Compare all six outputs and invalid cases to individual consumers. Keep native preparation and execution timings separate.
2. Compiler draft checks (FR-002 through FR-006). Overlay sources in memory. Report import, schema, lint, type and query facts in deterministic order. Compare against baseline diagnostics. Reuse unchanged lint, bound concurrency and snapshots, cancel stale work.
3. Desktop MCP tools (FR-001 through FR-006). Collect current settings and buffers, constrain access and size, associate checks with revisions, and advise the agent before editing. Reject stale checked writes. Test a real temporary project including malformed requests and no writes.
4. Evidence (FR-007). Package the Windows measurements with the damage fixture and correctness checks. Compare at least three batches after five warmups. Evaluate paired model tasks only with authorized access.

## AdaEngine Validation

Run compiler, scripting and desktop tests, verify invalidation over 100 edits, report p50/p95 and GC, run contributor profiles and independent review. Update StudioAgentInterface.md under AdaEngine.md and AdaScriptDiagnosticsAndPerformance.md under AdaScripting.md. Exercise the wrong and corrected damage example, verify navigation, build DocC and document unverified outcomes.
