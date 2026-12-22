# Feature Specification: Recover from Studio project errors

**Created** 2026-12-22 · **Status** Draft for human review · **Revision** 1

[Rendered proposal for desktop notifications](preview.png) · [Initial failure assessment](../../.specify/bugs/studio-bootstrap-notifications/assessment.md)

## User Scenarios & Testing

### User Story 1 - Understand and retry a failed operation (Priority: P1)

When opening a project or building it, I want one explanation of the failed step and a practical next action. I can try a safe, specific remedy directly from the card without leaving the editor.

**Independent test** Open a project with an unusable shared package cache, then repeat with a successful fallback and with an unrelated compiler failure.

1. **Given** dependency resolution failed because the shared cache is unreadable, **when** the operation finishes, **then** one card identifies the package and offers Retry without cache and Show log.
2. **Given** the same cache warning followed by success, **when** the workspace is ready, **then** no failure card appears. If a later build fails, its error takes precedence.
3. **Given** a known Windows compiler mismatch and an installed compatible toolset, **when** I select the named version, **then** Studio runs the affected operation once with that toolset. Without a verified match I see guidance and the log.
4. **Given** a pending retry, **when** I click twice, **then** at most one attempt runs. Success resolves the card, cancellation ends progress and failure updates it with the latest reason.

### User Story 2 - Get help for an unfamiliar failure (Priority: P1)

I want the Studio assistant to diagnose, fix and verify a failure without manually assembling the context.

**Independent test** Trigger an unclassified package description error with another project window open and an existing conversation draft.

1. **Given** a failed operation, **when** I choose Fix with AI, **then** the original project's assistant opens with an editable request to investigate, make the smallest suitable fix and rerun the failing check. Existing text, attachments, session and mode survive.
2. **Given** a draft, **when** I review it and press Send, **then** the usual assistant and permission rules apply. Selecting the card alone sends no diagnostic or prompt. A read-only mode may explain the required change and how to enable edits.
3. **Given** an unavailable assistant, **when** I inspect the card, **then** I can still read the recommendation, inspect the log and copy a safe summary. Offer existing setup where available.

### Edge Cases

Cover concurrent operations, two project copies with the same name, a closed window, restarted Studio, a newer successful run, missing tools, offline retries, cancellation and repeated clicks. Test empty, truncated, multiline and hostile output, secrets, long names, and a warning followed by an unrelated authentication or build error. Never infer the original screenshot's terminal cause from its first lines.

## Requirements

### Functional Requirements

- **FR-001** Desktop Studio must use the final result of workspace preparation (resolve, describe and indexing build) and explicit project builds for one terminal report per operation. Progress alone cannot post a failure or prematurely show Ready. Preserve independent failures, Activity cancellation, full local output and existing settings navigation where relevant.
- **FR-002** Each failure must identify the project and failed step, explain the best supported cause in plain language and give a next step. Show log opens the relevant local output. When evidence is insufficient, name the failed step and offer investigation without guessing a cause.
- **FR-003** Offer Retry without cache only on a failed dependency fetch with evidence of a shared-cache problem and no stronger competing cause. Retry once with shared dependency caching disabled, using the existing resolution policy and normal remaining steps. Do not clear caches, remove lockfiles, request version updates or change global settings.
- **FR-004** For the reproduced Windows STL1000 Clang incompatibility, offer the named compatible installed MSVC toolset only after checking its availability and compatibility. Use it for this retry and its child processes only. Give installation or toolchain selection guidance if unavailable. No automatic installation or permanent switch.
- **FR-005** Require an explicit action for each retry. Bind it to the originating project, workspace location, operation and current attempt. Revalidate before execution. Render running state, disable duplicate actions and preserve cancellation. Resolve on verified success, including a subsequent successful run of the same operation. Keep history and reject late results. Never auto-loop.
- **FR-006** Offer Fix with AI on known and unknown failures when a matching assistant can accept a draft. Reuse the current chat in either desktop layout. Append the request once, retain user input and require normal Send. Respect the active provider, mode, permissions and workspace trust. Chat completion alone cannot mark a build successful.
- **FR-007** Generate a bounded summary from approved diagnostic fields such as step, recognized code, validated package identifier and safe relative source location. Omit raw logs, credentials, absolute paths and environment values. Untrusted text must never trigger mentions, attachments, skills or executable commands. Keep log access local. No new automatic uploads.
- **FR-008** Keep recovery actions in the live Studio session. System notifications may navigate only. Missing, stale or ambiguous targets cannot run remedies or open a draft in another window. Keep safe guidance and a copyable summary available when recovery is unavailable.
- **FR-009** Localize English and Russian cards and actions. Preserve dismiss, mark read and history behavior. Support wrapping actions and dynamic height, keyboard activation, focus return, accessible names, localized tooltips and visible hover, focus, pressed and disabled states.

### Key Entities

- **Failure** links the project, operation, failed step, evidence, current attempt and local log.
- **Remedy** identifies a supported action and the conditions required to offer and run it.
- **Assistant request** is editable, scoped to the current project and unsent until confirmed.

## Success Criteria

### Measurable Outcomes

- **SC-001** Every failure fixture produces one actionable result per operation. Successful fallback, cancelled and superseded attempts produce zero new failure alerts.
- **SC-002** One activation starts the offered remedy. Double activation launches one attempt. In all retry fixtures the card agrees with the verified result and global configuration remains unchanged.
- **SC-003** One activation prepares help in the correct project. Before Send there are zero diagnostic submissions. All adversarial fixtures preserve existing drafts and add no unintended references or secrets.
- **SC-004** On both desktop platforms at 320 and 420 point card widths in both languages, all available actions remain reachable by keyboard and pointer without overlap or cropped labels.

## Assumptions

This improvement covers desktop project preparation and builds across projects. Editor startup before a project is bound may provide local guidance only. Runtime, unrelated messages, mobile, web and external OS action execution are outside scope. A network retry can still fail. The pictured Yams warning and the separately reproduced compiler error are independent examples.

## AdaEngine Design

Swift tooling owns command results and scoped retry options. The project workspace owner selects the failed step and validates the operation. The notification center owns presentation, history and stable event identity. Reuse the existing Activity result for tracked builds. Keep executable state local to the live owner. The existing Studio assistant owns draft review, Send and tool permissions. Follow [conversation layout](../../Documentation/Designs/studio-conversation-layout.md) and [agent permissions](../../Documentation/Designs/ada-ai-external-mcp.md).

Prefer a direct remedy for high-confidence cases and assisted investigation for others. Automatic retries could repeatedly contact remote servers. Automatic log submission could expose private details. A generic settings link alone gives no remedy for a corrupted cache.

The [visual proposal](preview.png) uses Studio theme roles, bundled typography, Material Symbols and the current notification surface. It follows IntelliJ IDEA's compact diagnostic actions. Put the specific remedy first, then assistant and log. Keep mark-read and close in the header. Verify normal, narrow, scaled, long-label, running, unavailable, focus, pressed and hover states in rendered desktop Studio with both chat layouts.

Update the existing [Notifications and Activity guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioNotifications.md), linked from [DocC Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and [the editor guide](../../Editor/Documentation/Notifications.md). Verify the example from failed package fetch through retry and log inspection, plus the unsent assistant draft. Build DocC, check links and navigation, run notification, workspace and agent regression suites, and review rendered evidence on Windows and macOS.
