# Feature Specification: Faster AdaScript authoring for agents

**Work item** `048-adascript-generation` · **Created** 2026-12-19 · **Status** Draft for human review

**Input** Game authors want quick feedback when an agent writes AdaScript, simple rules for memory and parallel work, and reproducible evidence for performance decisions.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Check the project before writing code (Priority: P1)

A game author asks an agent to add damage to a character. Before generating the first patch, the agent needs to know which component holds health, what it may change and how to test the result. A wrong field can invalidate an entire patch.

**Independent test** Open a project with an integer health field, request the field and the damage rule, then repeat with the component removed.

1. **Given** a known component, **when** the agent requests context, **then** it receives the field, its type and default, the applicable APIs, access and lifetime constraints, and relevant test support in one bounded response.
2. **Given** two possible targets or a missing component, **when** the agent requests that target, **then** it receives alternatives or a missing prerequisite. It must not invent a binding. Creating a missing component is a separate explicit edit.

### User Story 2 - Repair a draft before saving (Priority: P1)

A project author wants an agent to repair its own mistakes without breaking a working scene. A diagnostic should point to the smallest useful edit.

**Independent test** Submit two unsaved files containing a typed damage function and a call that passes a string as the second integer argument. Correct the argument and resubmit.

1. **Given** a wrong argument, **when** the draft is checked, **then** the result identifies the file, argument, expected and actual types, and source position. Correcting it removes that finding. The project remains byte-identical.
2. **Given** an existing warning elsewhere, **when** the draft is checked, **then** the agent can distinguish existing findings from new ones. A failed prerequisite cannot yield a clean result.
3. **Given** a changed project revision, **when** an old draft is checked or applied, **then** the agent must refresh context and revalidate before a write.

### User Story 3 - Understand the cost of a change (Priority: P2)

A contributor wants to see whether a slow edit comes from project analysis, repeated schema work, script execution or agent retries. The measurements determine which optimization to pursue.

**Independent test** Compare two runs of a fixed gameplay fixture and a numeric loop. Verify results before comparing timings. Deliberately change the expected sum and confirm rejection.

### Edge Cases

Cover empty and malformed sources, missing imports, duplicate schema IDs, edits to imported enums, non-ASCII ranges, stale replies after cancellation, unavailable plugins, unknown dynamic calls, oversized drafts, and a row passed to an opaque helper. Return partial or unavailable status when evidence is incomplete. Never treat opaque access as safe for parallel writes.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** The desktop authoring agent must obtain a revision-bound summary before its first AdaScript patch. Include project-relative source roots, entry when present, enabled capabilities, type mode, requested symbols, available fields, and relevant examples. Support a focused follow-up for truncated results.
- **FR-002** Separate facts verified from the project from requested gameplay conditions. For damage, the author can specify nonnegative health, no healing from negative damage, and a floor of zero. Supply examples with expected outputs. Proposed game rules require tests and cannot be inferred as project facts.
- **FR-003** Check a set of in-memory source replacements or additions together with unchanged dependencies. Include current editor buffers. Reject paths outside the authorized source roots, duplicate canonical paths, unsupported operations and requests beyond existing tool limits. Do not write, execute scripts, start play, contact a provider or change editor state during either check.
- **FR-004** Return the revision, checks performed and omitted, diagnostic category, severity, relative path, available zero-based UTF-16 range and a targeted repair hint when supported by evidence. Preserve separate type, lint, import and schema policies. Unknown types stay unknown. Explain whether a finding is advisory or blocking. Preserve existing build, test and write authorization.
- **FR-005** Show inferred query reads, writes, deferred commands and opaque uses. Recommend passing values to pure rules, writing the result once in the owning loop and keeping borrowed views local. Report when explicit access declarations are needed. Do not assert general purity or lifetime safety.
- **FR-006** Reuse analysis of unchanged inputs within a revision. Invalidate affected results on source, dependency, option or plugin changes. Bound retained revisions to the current project snapshot and active requests. Release stale results on cancellation or project close. Parallel file checks must produce the same ordered findings as serial checks. Runtime entry remains serialized.
- **FR-007** Provide repeatable measurements with fixture revision, host, toolchain, warmup, sample count, median, p95, correctness checks and supported GC metrics. Separate file analysis, schema extraction, native source preparation, bytecode compilation and execution. Record missing metrics explicitly. Keep existing ECS benchmarks available on their supported hosts.

### Key Entities

A **project snapshot** identifies the current sources and configuration. A **request** selects a target and optional gameplay conditions. A **draft** overlays files on a snapshot. A **finding** identifies evidence, location, severity and scope. A **measurement** ties a verified output to a workload and environment.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** For the health fixture, one initial response of at most 4 KiB contains all requested prerequisites or identifies exactly what is missing. Repeated requests for an unchanged revision return stable facts. Larger replies indicate omissions.
- **SC-002** The wrong-type, missing-import, duplicate-ID, stale-revision and outside-root cases all produce their expected findings, with zero project mutations. In a separate execution check, damage inputs (5,2), (5,7), (5,-1) and (0,1) return 3, 0, 5 and 0.
- **SC-003** On ThirdPerson and MedievalArena, at least 3 runs of 51 measured iterations after 5 warmups show equivalent findings and schema outputs. Target at least 2× lower median time for the complete six schema products on MedievalArena versus the existing six calls on the same host, with no p95 regression on ThirdPerson. Compare all products including errors and ordering.
- **SC-004** Run a paired evaluation of 10 fixed authoring requests three times per condition with the same model, settings, project and test budget. Report first-patch test pass rate, context and generated tokens, tool round trips, time to first passing patch, failures and timeouts. Target 20% lower median time to a passing patch with no drop in success rate. Count timeouts at the full budget. Without an authorized model run, mark this outcome unverified.
- **SC-005** For 100 successive edits, serial and parallel checks agree exactly, no obsolete reply is published and no prior snapshot remains owned by the cache after quiescence. Report peak and retained memory separately where measurable.

## Assumptions

The proposed first client is desktop Studio on Windows and macOS. Shared compiler behavior stays portable. Mobile and web retain their existing tools until separately verified. No UI, language syntax, VM threading change, model training, provider integration or new general-purpose standard library is proposed. An example collection of typed pure rules is sufficient to test demand for a library. Thresholds are proposed acceptance goals.

## AdaEngine Design

**Existing contract.** The compiler core supplies analysis, schemas and query capabilities. Studio exposes project context, API descriptions and file diagnostics. Runtime setup resolves native registrations. The embedded Gravity runtime uses serialized entry. Static checks alone cannot prove runtime behavior.

**Ownership and alternatives.** AdaScriptCompilerCore owns source facts and reusable analysis. AdaScripting owns plugin loading, schema validation order and VM lifetime. Desktop Studio agent tools own the revision, authorized overlay and presentation of diagnostics. Benchmark tooling owns measurement. Prefer a single schema result per source set over six concurrent parses with duplicate allocations. Preserve validation order and per-consumer error semantics. Independent file checks are eligible for bounded concurrency. Explicit input/output examples work with current scripts and keep new contract syntax out of this change.

**User documentation.** Update [Agent Interface](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAgentInterface.md) under [Agents and automation](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and [Diagnostics and Performance](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptDiagnosticsAndPerformance.md) through [AdaScripting topics](../../Sources/AdaScripting/AdaScripting.docc/AdaScripting.md). Verify the damage example, failing draft, corrected tests and benchmark instructions on supported hosts. Build DocC, check links and navigation, and state limits of static validation and unsupported metrics. No visual surfaces change.
