# Feature Specification: Playground workflows in native Ada AI chat

**Branch**: `codex/native-adaai-chat`
**Created**: 2026-12-26
**Status**: Approved

Desktop and mobile Studio creators can answer generated forms, agree on a goal, verify the game, and select assets without leaving their Ada AI conversation. The Playground workflows in [069](../069-playground-agent-activity/spec.md) and [068](../068-playground-autonomous-testing/spec.md) are the interaction reference.

## User Scenarios & Testing

### Answer a generated question (P1)

Ada asks which camera the laboratory level should use and offers options, a custom answer and a skip action. A streamed card becomes interactive when ready. Submitting once resumes the same conversation with the answers the creator reviewed. Reopen the project during a pending form and recover the draft. Interrupt a form during streaming and verify the partial form is read-only and the creator can retry the request.

### Approve a goal and follow its plan (P1)

The creator requests a first playable level. Ada proposes a goal, assumptions, out-of-scope work and ordered steps. The creator can revise, dismiss or run the plan. Confirm that Run starts a Build turn for that exact plan in the current conversation and follows ordinary action permissions. Interrupt a run, reopen it and confirm the visible status distinguishes verified steps from reported progress and offers a retry without replaying committed edits.

### Verify gameplay (P2)

After a substantial gameplay change, the creator sees a checklist and can play manually, run a scenario with Ada on a supported runtime, or decide later. In manual Play, mark individual checks as working or as issues and continue in the same conversation. On a capable runtime, run a known passing scenario and a known failing one. The report names the tested revision, checkpoints, and expected versus observed values. A manual-only target offers an actionable explanation and retains the checklist.

### Select assets for the project (P2)

Ada proposes verified Store results grouped by role. The creator previews alternatives, selects multiple compatible items, chooses a primary model for roles that need one, and adds optional per-item notes. Refresh one role and keep selections and notes elsewhere. Confirm the selection and observe actual import receipts. Cancel before the project write, simulate a required download failing, then retry. The project keeps its original state on cancellation/failure and reports the committed files on success.

### Edge Cases

- Stop, reconnect, failed streaming and concurrent conversation switches cannot submit an action for a different owner. A superseded or stale plan, selection or playtest remains readable and offers a current-revision action when appropriate.
- Unavailable authentication, an empty Store reply, a removed listing, a failed preview and missing size have distinct states. A creator can skip a role without losing choices elsewhere.
- If the system cannot run or observe a check, report it as unavailable or unverified. A launched game, a screenshot, or a model claim alone cannot mark an assertion passed.
- A compact layout, large text, the on-screen keyboard, landscape and split view preserve draft state and access to submit, cancel, Play and navigation.

## Requirements

- **FR-001.** Expose a host-appropriate game-design interview in the native Ada AI workflow. Native Ada AI produces structured A2UI v0.9.1 responses for meaningful choices. Use the existing native form catalog and renderer, surface identity, host-side validation and authoring destination. Show receiving, ready, submitting, submitted, interrupted and failed states in the owning transcript. Controls expose labels, validation and a useful recovery action. Preserve editable data on retry and persist it using the current conversation storage.
- **FR-002.** The active goal and current step remain discoverable near the composer. The expandable plan shows assumptions, steps and completion/blocked/stopped state. Ada may propose and revise a plan before approval using a review-only path. Running an approved revision starts an ordinary authorized Build turn. Approval does not apply an edit by itself.
- **FR-003.** Guided Play uses the existing native Play destination, including mobile touch controls. Show a dismissible checklist, defer and resume, individual recorded feedback and a return to the owning chat. Enable Ada-run scenarios only where the host can execute a bounded scenario and verify the requested checks. Gate any required capability at the host and explain what the creator can still test.
- **FR-004.** Use a native host card for catalog-backed Store selection. Show a trusted thumbnail, source, author, license and download size when available. It supports multi-selection, a primary choice where required, notes, retry, skip and an explicit submit. Use a single aligned group list on compact screens with the chosen count and action reachable without horizontal scrolling. Retain unaffected choices when searching again.
- **FR-005.** Route forms, plan execution, Play and imports through existing host authorization and permission boundaries. Scope records and actions to project, conversation, agent and relevant revision. Validate Store identities before fetching; do not treat model-authored links, notes, or preselection as purchase or import approval. Stage confirmed imports before committing, retain Undo where the project path supports it, and report real file progress, errors and receipts.
- **FR-006.** Keep the interaction and state semantics consistent in the desktop Agent workspace/sidebar, the iPhone/Android workspace, and supported iPad layouts. Use existing AdaUI controls, localization, typography and theme. Desktop supports visible focus, hover, pressed and persistent selection. Mobile supports 44 × 44 pt targets, safe areas, accessible names, text scaling and an accessible path for every essential action.

### Key Entities

- **Chat form** — a conversation-owned A2UI surface, readiness, validated fields and submission record.
- **Goal and plan** — the intended result, project revision, assumptions, ordered steps, approval and evidence-linked progress.
- **Playtest** — a checklist or scenario, the tested revision, manual observations or runtime assertions, and the final outcome.
- **Asset selection and import receipt** — grouped verified references, choices, notes, required downloads and committed files.

## Success Criteria

- **SC-001.** A repeatable fixture covers all four flows in a single conversation on each supported presentation using the same sample level, including successful completion and one stop or failure followed by recovery.
- **SC-002.** Reloads, project/session switches and repeat submissions produce zero cross-project actions and zero duplicate commits. Persisted choices and reported outcomes match the actual selected assets and runtime receipts.
- **SC-003.** Desktop and compact mobile captures in English and Russian establish that labels and essential actions stay readable at normal and increased text size. Verify keyboard use and touch hit areas on the supported runtimes.
- **SC-004.** A working user-guide example starts with an A2UI question, runs an approved plan, selects a Store model, and records manual or verified playback. Navigation, offline content and guide links pass their checks.

## Assumptions

- Scope is the built-in Ada AI chat. The four workflows do not require Playground teamwork, scene-follow camera, viewport changes or new external-agent features. Existing external-agent A2UI routing remains compatible.
- Manual Play and recorded feedback are required on supported native layouts. Automated assertions and Store actions are capability-gated until their production runner or Store route is available. The improvement includes the mobile Store route and host registration. Preserve public read-only search where the catalog allows it. Authenticate protected operations and confirm selected files before starting the staged import.
- Mobile covers the existing iPhone/Android workspace plus both supported iPad presentations. Verify an actual Apple touch runtime and Android runtime and report unavailable platform evidence. A narrow desktop panel uses the same content hierarchy with desktop interaction semantics.

## AdaEngine Design

- Keep the shared AdaUI transcript, native A2UI catalog, scoped storage and editor actions. Populate the current desktop agent workspace and mobile compact/expanded surfaces with shared state and native cards. Reuse typed host receipts and documented tool boundaries. Keep interactive forms distinct from inert display content. Do not copy the WebUI shell or add a new chat framework.
- Desktop native scenario tools can provide input, snapshots, frames and logs. A mobile runtime can step supported AdaScript logic and open visible Play. Define explicit assertion receipts and capability negotiation so visual/touch/audio criteria require an appropriate observed runtime or manual feedback.
- Extend the native Ada AI Store contract via the existing verified catalog and import path. Keep multi-select, per-file progress, and transaction receipts in host cards so they use trusted catalog references and actual importer state. Today desktop availability already depends on the platform and Cloud negotiation. Review a mobile client/server contract change against the Cloud capabilities and existing authorization before marking mobile Store support complete.
- Update [Agent Interface](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAgentInterface.md), [A2UI](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioA2UI.md) and [Mobile Agent Tools](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileAgentTools.md) as applicable, their source/offline counterparts and the [Agents and automation](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md#agents-and-automation) navigation. Verify the laboratory example, offline documentation and relevant localization and runtime fixtures.
- Visual proposal is the interactive `../../.build-tools/native-adaai-chat/redesign/preview.html` with desktop and mobile captures in the same directory. The approved visual direction uses existing Studio colors, fonts, and AdaUI controls.


### Approved visual revision

- Give workflow cards a type, title, meaningful status and a primary action. Keep related actions on one row where their measured labels fit, and wrap at narrower widths. Keep goal steps visible and disclose assumptions and out-of-scope work on demand. Put dismissal in the goal actions menu. Preserve errors, progress and host-owned results beside the relevant card.
- Keep visible plan context near the input when a goal is running or when newer chat content moves it out of the current context. Make that context link return to the owning card. The link can be omitted for a pending goal already at the end of the conversation.
- On phones, reserve distinct layout bounds for the header, transcript, composer and navigation. In the header, group chat mode and actions with the Studio's existing regular glass. Keep usage accessible through the header, outside the transcript. Give the input, attachments and Send a single compact glass backing. Preserve the existing Files, Play, attachment and voice entry points. Keep Chat and Files in the shared glass tab bar and Play as an adjacent floating action.
- Use opaque themed cards for A2UI, goals, playtests and asset rows. Provide a regular opaque navigation and input treatment when iOS Reduce Transparency is on. Keep 44 pt iOS and 48 dp Android workflow and chat control targets clear of adjacent controls, the screen edges, and keyboard focus.
- On desktop, keep the workbench and native chat layout dense, with a quiet caption and easier access to the primary card action. Reuse shared focus and menu semantics. Verify Russian and English text, narrow panels, collapsed and expanded details, responsive mobile cards, and safe touch and keyboard use.
