# Feature Specification — ChatGPT plan in mobile and hosted Web Studio

**Created** 2026-12-11
**Status** Draft for approval
**Work item** `specs/022-chatgpt-plan-studio`
**Visual proposal** [Provider settings preview](preview.html)

## User Scenarios & Testing

### Story 1 — Connect on iOS, iPadOS, or Android (P1)

From **Agent → Providers**, the user selects **Continue with ChatGPT**, grants plan usage in the system browser, and returns to the same project and settings. The provider shows the connected account and the user can send an eligible agent request through their plan.

- With an eligible account and consent, verify that a streamed turn completes and that an editor tool can read the open project.
- Cancel in the browser or dismiss Studio while waiting. The user can retry from settings and the pending operation expires without changing the existing provider.
- Grant identity alone. Studio shows that plan usage is disabled and offers to reconnect with consent. The plan is never charged in this state.

### Story 2 — Connect on hosted Web Studio (P1)

From **Your assistant**, a signed-in Ada Cloud user selects **ChatGPT plan** and authorizes it. Studio returns them to the same project and restores their assistant settings or composer.

- From a fresh browser session, independently verify connection, a completed streamed turn, and an editor tool call. Existing Cloud project access is unaffected.
- When the user is signed out of Ada Cloud, require the existing Cloud sign-in before creating a provider connection and resume the intended setup step afterward.

### Story 3 — Manage the connection and recover (P2)

Settings show the connected ChatGPT account, plan status, **Manage usage**, and **Disconnect**. After first-time plan consent, a dismissible confirmation explains how eligible requests use the plan. The composer identifies requests routed through the plan and links to usage settings. Users can connect a different ChatGPT account by replacing the existing connection after a successful authorization.

- A replacement flow that fails or is cancelled leaves the previous connection intact.
- When usage is limited, keep the connection and link to usage settings. When access is revoked, stop new plan requests and offer reconnection. Leaving the plan requires an explicit provider selection.
- On disconnect, prevent new plan requests and invalidate the stored connection. Navigating away, resuming, or finishing an older sign-in attempt cannot restore it.

### Edge Cases

Cover decline, ineligible plan or workspace, service unavailable, expired callback, callback replay, concurrent attempts, account switch during authorization, token refresh failure, missing capability, and active-turn provider changes. Remain in the current project with actionable recovery. A connected identity and an authorized plan are distinct states.

## Requirements

### Functional Requirements

- **FR-001** — Offer **Continue with ChatGPT** in the existing mobile Codex provider card and hosted Web assistant settings when Ada Cloud advertises this capability for the environment.
- **FR-002** — Link the consent to the initiating Ada Cloud account and session. Complete it only from the same authorized transaction, then restore the originating surface. Maintain separate credentials for staging and production.
- **FR-003** — Display plan usage only after OpenAI grants the relevant permission. No automatic charge to the Ada AI wallet or the user's API key. Verify eligibility on a completed inference turn.
- **FR-004** — Support streamed assistant messages, cancellation, and existing project tool permission checks. Where supported by the selected model, preserve image input. Show image generation as unavailable for this provider in the first release.
- **FR-005** — Keep one ChatGPT connection per Ada Cloud account for the first release. Existing mobile Device Code sessions and local Web development Codex remain available as separate paths.
- **FR-006** — Keep provider credentials out of browser/native storage, client-visible URLs, project files, and logs in the hosted integration. End the renewable OpenAI session on disconnect where supported and clear local service access even if revocation fails.
- **FR-007** — Provide English and Russian copy, accessible progress and error states, visible keyboard focus on Web, and at least 44-point mobile action targets. Follow the proposed placement and states in the preview.

### Key Entities

- **ChatGPT connection** — The verified OpenAI identity and plan permission associated with an Ada Cloud account in one environment.
- **Authorization attempt** — A short-lived transaction associated with the initiating Ada Cloud session, platform, and return location.
- **Plan turn** — An agent request authorized against the active connection and routed through eligible plan usage.

## Success Criteria

- **SC-001** — On iOS/iPadOS, Android, and hosted Web, complete a staging flow from a disconnected provider to a streamed agent turn with a real project tool call, with zero device codes entered and zero API keys supplied.
- **SC-002** — Consent denial, cancellation, expiry, replay, and cross-session attempts leave the active provider and project intact. No additional inference is admitted after disconnect.
- **SC-003** — Verify plan usage on a test account and verify the corresponding request does not debit the Ada AI wallet.
- **SC-004** — Check rendered disconnected, pending, connected, and error states on all in-scope surfaces including narrow and enlarged-text layouts, both locales, keyboard navigation on Web, and touch targets on mobile.

## Design Notes

Use the existing Ada Cloud identity and hosted assistant boundaries. The browser already has a development-only Codex transport and hosted Ada AI with its own wallet. Native mobile currently starts and polls Device Code. The new path uses the official hosted authorization and eligible Responses traffic. OpenAI tokens are handled server-side. Match the partner contract confirmed by OpenAI before configuring scope, model discovery, or routing. Keep execution of editor actions in the existing client tool hosts.

Use a separate OAuth client per environment, shared by mobile and Web within that environment. Ada Cloud handles the OpenAI callback. Native returns via a verified HTTPS App/Universal Link carrying a short-lived single-use code bound to the initiating app session. Web returns to a trusted existing Studio route after validating the transaction. Stage with organization-member testers before public publication.

**Assumptions for review** — The first release connects a provider to an existing Ada Cloud account. iOS includes iPadOS. Desktop and visionOS are outside this first release. Existing Device Code remains available during rollout. The preview uses a sample account. The exact callback path and verified mobile return domains are finalized before OAuth review.

## Dependency and Registration

Request **Sign in and ChatGPT plan use for AI requests**. Public rollout depends on OpenAI enabling hosted plan usage, approving the OAuth configuration, and publishing the production client. The hosted partner contract and access for the AdaEngine OpenAI Platform organization have yet to be verified.

Proposed organization/product name is **AdaEngine / Ada Studio**. Website is **https://adaengine.org/**. Hosted product is **https://playground.adaengine.org/**. The form also requires the submitter's work email and name.

**Product description for the interest form**

> Ada Studio is the companion editor for the open-source AdaEngine game engine. Developers create and edit AdaScript projects and scenes in mobile Studio (iOS, iPadOS, and Android) and the hosted Ada Studio Playground. We want users to connect their ChatGPT account from Agent settings and use their eligible ChatGPT plan for streamed coding-assistant requests. The assistant uses project context and Studio tools to help users edit scripts and scenes. Projects remain associated with the user's Ada Cloud account. Our intended integration uses a shared server-side OAuth client per environment and a system-browser sign-in on mobile.

[Interest form](https://openai.com/form/sign-in-with-chatgpt-interest/) · [Client review](https://developers.openai.com/siwc/request-client-id) · [Native OAuth](https://developers.openai.com/siwc/native-mobile) · [Hosted OAuth](https://developers.openai.com/siwc/website) · [Preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)

## User Documentation

Update `Editor/Documentation/MobileAgentTools.md` and `Editor/Documentation/StudioWeb.md`. Link the new workflow from the provider section of `Editor/Documentation/EditorGuide.md`; check discoverability in the bundled documentation catalog. Include connection and disconnect instructions, plan eligibility, the difference between billing paths, and recovery for denied consent and usage limits. Verify links, regenerate bundled documentation as required, run Web localization checks, and follow the documented example on staging against each supported surface.
