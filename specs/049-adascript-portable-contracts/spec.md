# Feature Specification: AdaScript contracts and draft checks across Studio

**Work item** 049-adascript-portable-contracts · **Status** Proposed for human review · **Date** 2026-12-19

**Input** Bring the desktop AdaScript context and draft checks to mobile and web Studio. Allow authors to opt into compiler-checked rules independently of strict typing. Explain any condition the compiler cannot establish before execution.

## Clarifications

### Session 2026-12-19

- Q: When should conditions depending on gameplay values be checked? → A: Only during compilation. Report the locations where verification is inconclusive.
- Q: How should agents and authors control adoption? → A: Make contracts the default for AI-generated AdaScript, allow disabling them in project settings and teach the bundled coding skill the rules.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Check the same draft on a phone and in a browser (Priority: P1)

Before editing a character, an agent asks which field contains health and what rules apply. It checks a proposed helper and its caller together before saving either file.

**Independent test** Open the same project in iOS Studio and browser Studio. Rename the health field in an unsaved buffer. Request the new field, submit an invalid two-file edit, correct it and resubmit.

1. **Given** a current project, **when** the agent requests the field, **then** it sees the unsaved name, type, default, effective checking modes, relevant function rules and a revision. User examples are labelled separately from compiler facts.
2. **Given** a string in the second integer argument in strict mode, **when** the agent checks the draft, **then** it sees the same new type error and location as on desktop. Changing the argument to an integer removes the error. No save, Undo entry, Play session or test run occurs.
3. **Given** a failed mobile autosave, **when** checking the draft, **then** use the live buffer or explicitly report that current text is unavailable. Never silently substitute the last saved file.
4. **Given** another edit, a project switch or a cancelled request, **when** an obsolete reply arrives, **then** it cannot replace the current result. The agent refreshes context before retrying.

### User Story 2 - State an assumption and a guarantee (Priority: P1)

A game author wants a damage function that accepts nonnegative health, ignores negative damage and never returns more than the starting health.

**Proposed source example**

~~~ada
@contracts

@requires(health >= 0)
@ensures(result >= 0)
@ensures(result <= health)
@pure
@noAlloc
func damage(health: Int, amount: Int) -> Int {
    if (amount <= 0) {
        return health;
    }
    if (amount >= health) {
        return 0;
    }
    return health - amount;
}
~~~

**Independent test** Check calls with known, invalid, unknown and guarded health. Change the last return to a negative constant on a reachable branch.

1. **Given** the example, **when** checking each return under the entry condition and the preceding branch guards, **then** both guarantees are established. The four gameplay examples (5,2), (5,7), (5,-1) and (0,1) still yield 3, 0, 5 and 0 in separate ordinary execution tests.
2. **Given** a caller with checking enabled, **when** it calls damage(-1, 2), **then** compilation fails at the first argument with the failed condition. A call with health of unknown sign reports an unverified condition. A preceding guard excluding negative health removes that warning.
3. **Given** a reachable return of -1 under valid inputs, **when** compiling, **then** the broken guarantee is an error at the return, with a reference to its declaration. No runtime assertion is emitted.

### User Story 3 - Keep a frequently called rule simple (Priority: P2)

An author marks a rule as pure and free of explicit heap allocation. They need to know about indirect work as well as local code.

**Independent test** Compare a scalar calculation with a global write, a temporary list, a helper allocating a list and a call through an unknown callback. Explain the effect or uncertainty and identify the call path. The rule editor need not run the game.

### User Story 4 - Decide once for the project (Priority: P1)

A creator wants automated help to include meaningful conditions by default. A collaborator can turn the checks off for the whole project without deleting any annotations or changing strict typing.

**Independent test** Open an older project with no contracts setting. Ask the agent to create a health rule. Turn contracts off, reopen the project on another host, repeat the request, then enable checks for the whole project.

1. **Given** a missing setting, **when** the agent creates a new rule file, **then** it uses Auto, adds @contracts and expresses known conditions. Existing unrelated files and project settings are untouched.
2. **Given** Off, **when** the source already contains @contracts, **then** the compiler skips contract obligations, the agent adds no contract annotations and existing source text is preserved. Ordinary diagnostics, draft checks and tests remain available.
3. **Given** Whole project, **when** a file without @contracts calls an annotated function, **then** the contract checker evaluates the call. Changing the mode invalidates prior drafts. Switching back to Auto restores file-level behavior.

### Edge Cases

Cover missing or ambiguous symbols, a missing compiler bridge, disabled plugins, excluded files, malformed paths, Unicode ranges, size limits, simultaneous requests and edits in imported modules. Include malformed annotations, conflicting bounds, impossible entry assumptions, multiple exits, unreachable branches, unsupported expressions, arithmetic overflow, recursion, dynamic calls and projects with no new settings. Missing evidence cannot produce a verified claim.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** Expose the two read-only operations in desktop, iOS Studio and the current browser Studio agent workflows, including supported direct and hosted providers. Advertise only supported operations. Agent guidance requests context before the first AdaScript patch and checks complete proposed files before saving. Keep build, test, Play, permissions and existing write approvals separate.
- **FR-002** Preserve the 048 context and check behavior. Include source root, entry, capabilities, effective type and contract modes, requested symbols, constraints, relevant examples and revision. Bound the initial context to 4,096 UTF-8 bytes with an explicit omission or a narrower follow-up. Preserve missing and ambiguous results. Proposed conditions and examples never silently become compiler rules.
- **FR-003** Analyze 1–64 complete source additions or replacements with at most 512,000 UTF-8 bytes of content against the current authorized project including unsaved edits and dependencies. Enforce stricter host limits. Reject invalid paths, aliases, duplicate canonical paths, unsupported changes and stale revisions. Preserve all sources, undo history, scene and runtime state. No provider request, script execution or compilation subprocess is needed for either operation.
- **FR-004** Report performed and omitted checks, new versus existing findings, severity, relative path, zero-based UTF-16 range and a repair hint where known. Preserve query access facts and prioritize new blocking findings in bounded replies. Respect transport budgets by omitting whole entries and reporting truncation. Never cut a JSON response mid-entry. Unknown inputs and missing prerequisites must be explicit. A cancelled, superseded or stale check cannot authorize a write. Invalidate results on changes to configuration, dependencies, plugins, buffers or project identity. Release obsolete snapshots.
- **FR-005** Use the independent project setting build.adaScriptContracts. It accepts auto (default when absent), project and off. Reject invalid values with a configuration diagnostic. Keep dynamic and strict typing independent. Under Auto, check files with @contracts before the first declaration. Report misplaced or unenabled contract declarations with a targeted fix. Under Whole project, check all project sources without requiring a marker. Under Off, suppress contract analysis and treat well-formed contract annotations as inert even in marked files. Keep ordinary syntax, import and type errors. Only enabled callers incur call-site contract diagnostics. Explain unchecked boundaries.
- **FR-006** In the first version support typed synchronous free functions, named parameters, and result in postconditions. Repeated @requires and @ensures clauses are conjunctive. Support integer and Boolean literals, parameter references, scalar comparisons, Boolean connectives and safe integer addition and subtraction. Conditions must be Boolean and side-effect free. Reject invalid names, types, syntax, unsupported contract expressions and proven inconsistent prerequisites. Reserve result only within postconditions and reject ambiguous bindings.
- **FR-007** Check preconditions at statically resolved calls, including imports. Check guarantees on all reachable normal returns using declared prerequisites and path facts. Establish simple bounds from constants, comparisons, guard exits and safe linear differences such as the damage example. Do not assume unchecked arithmetic, termination, opaque calls or an unverified guarantee. Invalidate dependent results when a signature, contract or relevant body changes.
- **FR-008** Distinguish proven, violated, and unverified obligations. A demonstrated violation on a feasible path is a compilation error. Insufficient evidence is a nonblocking warning, including in strict type mode. Identify the specific clause, location and missing fact. Offer a guard or a narrower input type when justified. A draft with unresolved obligations cannot be described as fully verified. Keep independent type errors intact.
- **FR-009** Check @pure and @noAlloc independently. Pure rules may use local scalar state but cannot mutate external state, access mutable world data, perform I/O or depend on time or randomness. No-allocation rules exclude known script heap construction, including temporary collections and allocating helpers. Follow resolved calls transitively. Diagnose demonstrated violations, report opaque effects or unresolved cycles as unverified, and distinguish source-level checks from VM internals, garbage collection and total memory consumption.
- **FR-010** All contract checks are static. Apply them consistently in draft analysis, source diagnostics and actual compile, build, test and export paths, including browser builds. Remove authoring annotations during lowering. Emit no assertions, runtime branches, wrappers, extra allocations or VM callbacks for contracts in any configuration. Contract facts never authorize unsafe optimization, concurrency or extra access to world state.
- **FR-011** Offer Auto, Whole project and Off in the project settings of desktop, iOS and web Studio. Save the choice with the project and preserve it across reopen, sync and export. Never persist it as a provider preference. Missing values require no migration. Changing modes leaves source files, unrelated settings, @strict and ordinary build policies intact. On save failure show the error and keep the last committed policy authoritative. Reject stale checked writes after a policy change.
- **FR-012** Include policy, effective file checking and compiler support in agent context. Use the same rule for new, resumed and repair sessions. In Auto, agents opt new gameplay rule files and new callers of contracted rules into checking by default. Avoid silently enabling checks across unrelated existing declarations. Put new rules in a dedicated file when necessary. In Whole project, use clauses without redundant file markers. In Off, agents must respect the override even when a prompt, stale skill or example says otherwise. Do not remove prior annotations, edit the setting or weaken conditions to get a passing build. If the policy cannot be established, request current facts before generating annotations.
- **FR-013** Teach the shipped AdaScript coding skill the policy, conditional examples, the compile-only distinction and the context/check workflow. Keep the essential rule in the default agent instructions even if a session never opens the skill. Deliver consistent guidance through the desktop, mobile and web skill catalogs.

### Key Entities

A **snapshot** identifies current buffers, project inputs and checking modes. A **draft** overlays proposed sources. A **contract** is a set of declared conditions and effects. An **obligation** is one condition at a call, return or effect site. A **finding** records the outcome and the evidence available to the author.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** Desktop, iOS and browser fixtures with identical settings agree on symbol resolution, ordered findings, contract outcomes and UTF-16 locations after normalizing host identifiers. The initial health response fits 4 KiB. No fixture changes persisted content, Undo depth or running game state.
- **SC-002** On each host, the wrong-type, missing-import, duplicate-path, stale, oversized and unavailable cases cannot return a clean result. A corrected draft clears its new issue. Across 100 edits, overlapping checks and a project switch, zero obsolete results are published.
- **SC-003** The example verifies both bounds. Negative literal health blocks compilation, unknown health yields a precise warning, guarded health passes and an invalid return blocks compilation. Repeat across both typing modes, file and project opt-ins, and imported callers. Check all four gameplay results separately.
- **SC-004** Tests distinguish a scalar helper, a world write, a temporary list, indirect allocation, unknown callbacks and recursion. No unsupported effect is reported as proven safe. Equivalent annotated and annotation-free fixtures produce identical executable instructions after excluding source location metadata, in debug and release.
- **SC-005** Verify tool discovery and invocation on the actual mobile and browser hosts, with new and legacy catalogs, planning and editing modes, and representative hosted and direct sessions. Unsupported versions remain usable with the old tool set. A mocked transport alone cannot establish hosted compatibility.
- **SC-006** On all three hosts, verify absent, auto, project, off and invalid settings, with dynamic and strict typing, marked and unmarked files. Exercise save failure, reopen, sync, project switch and stale revision rejection. Off suppresses findings for a violated contract while preserving an independent type error in the same file. Restoring Auto brings back the contract finding without source changes.
- **SC-007** Inspect effective agent instructions and the delivered skill on each host. Run the same new-rule and repair fixtures with Auto, Whole project, Off and unavailable capabilities. Verify the default marker, no redundant marker, no new annotations under Off and no policy writes. Exercise old session history and disabled optional skills. Confirm each claimed live model behavior separately from deterministic prompt and tool tests.

## Assumptions

The mobile target is the existing iOS Studio host. The web target is the current browser Studio and its embedded player. This extends the desktop scope of [048](../048-adascript-generation/spec.md). The only new control is a project-level contracts choice. Scope excludes a visual redesign, runtime contract modes, general theorem prover, optimizer, new VM threading model or automatic source rewriting. The nonblocking treatment of inconclusive checks is a proposed default for review.

## AdaEngine Design

**Visual proposal.** [Interactive settings preview](settings.html), revision a95bfef48d1d39344ef490e3908b8adc3377eea744f9ae88ed8de26f2b05edf9. Follow the compact grouped settings in the existing Studio Runtime page and Godot project settings. Desktop uses the existing selection buttons below Type Checking and commits with Save. Put the mobile choice below the project name in MobileEditorProjectSettingsScreen, with wrapping and at least 44 pt targets. Web uses the existing select control in a project-specific settings section reachable from project navigation. Mobile and web commit the choice on selection, with a pending state and rollback on failure. Keep the effective state labelled, show localized help, handle keyboard, focus, disabled controls and touch, and verify English and Russian on real hosts at narrow and enlarged sizes. The HTML preview illustrates the three views and is not production UI.

**Proposed bundled skill text.** Update [ada-coding](../../Editor/Sources/AdaEditor/Assets/AgentSkills/ada-coding/SKILL.md) and its tool list. Link the rules from [ada-gravity-lsp](../../Editor/Sources/AdaEditor/Assets/AgentSkills/ada-gravity-lsp/SKILL.md). Use the same host policy before skill loading. Preserve the existing browser export through Editor/WebUI/scripts/agent-resources.mjs.

> Before writing AdaScript, read the current contracts policy and supported tools. Use editor.adascript.context for the exact symbols and conditions. In Auto, put @contracts before declarations in new rule files and new callers of contracted rules. In Whole project, omit the file marker. In Off, keep existing annotations and add none. Never change this setting yourself.
>
> Start with inputs, outputs and examples. Express actual caller obligations with @requires and promised results with @ensures. For damage, allow negative amounts when they must leave health unchanged. Do not add a nonnegative amount requirement to silence a warning. Use @pure only for calculations without external effects and @noAlloc only when direct and indirect work satisfies the restriction. Keep world writes in the owning system.
>
> Check complete proposed files together with editor.adascript.check using the current revision when available. Resolve proven violations. For unverified conditions, add a justified guard or report the missing fact. Refresh stale context. These checks do not run during gameplay. Build and execute the examples separately.

**Ownership.** Share contract parsing, semantic analysis, diagnostics and the platform-neutral draft data in AdaScriptCompilerCore. AdaScripting and native source preparation consume the same validated results. Keep host-specific document access, capabilities, revision guards and provider dispatch in Studio. Desktop currently owns part of the response formatting. Move that common behavior out of the desktop singleton. Mobile uses the active project service and live buffers, including edits that have not reached disk. Browser Studio uses the linked compiler through a read-only WASM bridge, with a serial fallback where workers are unavailable. Correlate asynchronous requests with the originating document and revision. Do not start a scene to obtain an analysis result or duplicate language rules in JavaScript.

**Compatibility.** Keep the desktop names editor.adascript.context and editor.adascript.check and the equivalent underscore bindings on the web. Preserve browser content-generation and Undo checks, mobile write policy and previous capability limits. The existing browser bridge limits source inspection to 512 files and a 1 MiB message. Reject oversized requests before transport. Do not send project snapshots to the provider as a fallback.

**Service dependency.** The current shared AdaAIToolContract and the separate ada_cloud StudioToolContract enforce exact tool definitions. Coordinate read-only context and check actions in the editor_adascript family across client and server, including legacy allowlists, without changing existing versioned definitions. Refresh the browser contract export. Preserve old session history and avoid reusing occupied version identifiers. Hide unsupported tools and explain unavailability. Hosted acceptance requires a compatible service and integration evidence. Deployment is separate from this design.

**Alternatives.** A third type-checking mode would prevent combining strict typing with independent contracts. Runtime guards would change gameplay cost and contradict the requested compile-only behavior. A separate browser parser could disagree with the actual compiler. Preserve existing build policy on each host and report effective settings.

**User documentation.** Update [Language](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptLanguage.md) and [Annotations](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptAnnotations.md) through [AdaScripting topics](../../Sources/AdaScripting/AdaScripting.docc/AdaScripting.md). Update [Agent Interface](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAgentInterface.md), [Mobile Agent Tools](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileAgentTools.md) and [Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) through [AdaEngine topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md). Document the three project modes and their precedence, including the default agent behavior. Show the example, bad and corrected drafts, unverified conditions, effects and unsupported hosts. Verify examples with the compiler and actual hosts, build DocC, validate offline catalogs, links and navigation.
