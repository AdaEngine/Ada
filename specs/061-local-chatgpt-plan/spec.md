# ChatGPT plan for local Playground

**Work item** 061-local-chatgpt-plan · **Created** 2026-12-23 · **Status** Draft for approval

A developer running Playground locally can sign in to ChatGPT directly, use their plan for assistant turns and keep their Codex CLI session independent. [Interactive visual proposal, revision 1](preview.html). The footer simulates outcomes. Accounts and models are illustrative.

## User Scenarios & Testing

### 1. Connect without a device code (P1)

A developer signs in to Ada on the local development server, opens **Your assistant → ChatGPT plan** and selects **Continue with ChatGPT**. They approve access in a browser window and return to the same project and draft. On first success they see how usage works. They choose a model and press **Continue**.

**Independent test.** Repeat with Codex absent, signed into another account, and waiting on a device code. Each time the developer can select a ChatGPT model. No terminal, manual code, key or change to Codex is required. Signing in alone spends no credits and never changes the active assistant mode.

### 2. Use the assistant with a known billing source (P1)

The composer identifies ChatGPT plan usage. In Ask mode a developer requests a cube, approves the proposed edit, sees the response finish and can undo the edit. A second prompt can refer to the first. The developer can stop a turn.

**Independent test.** Verify streamed text, a tool call, approval, a single edit, its result, conversation continuity and Undo. Repeat with a rejected edit, interruption, unavailable model and exhausted allowance. No alternate provider runs and the Ada wallet stays unchanged.

### 3. Return, retry or change accounts (P1)

The same Ada account can reuse its local connection after a restart. Another Ada account gets its own settings. Changing ChatGPT accounts keeps the working connection until the replacement is verified. Disconnect ends local access. A user who closes a sign-in window can immediately try again.

**Independent test.** Exercise two tabs, two Ada accounts and a server restart. Cancel or abandon one attempt and finish another. A late reply cannot overwrite the winning connection. Verify reconnection after expiry, cancellation during a switch, and isolation after logout.

### Edge Cases

Cover blocked popups, a busy callback port, closed settings, reload, timeouts, denied access, identity-only permission, failed renewal, empty catalogs, malformed replies, unavailable storage, offline service, limits and incomplete streams. Give each failure an action the user can take. A failed catalog load offers retry without forcing another login. A lost session requires Ada sign-in.

## Requirements

### Functional Requirements

- **FR-001** Offer this connection to signed-in users on the local development launcher, independent of Codex installation, ownership and flags. Preserve Ada AI, custom endpoints and **Your API key → Codex**. Leave hosted Playground, static previews, exported games and native Studio unchanged.
- **FR-002** Keep the original project and draft. Allow cancellation and immediate retry. Closing settings, changing modes, logging out or starting a replacement attempt invalidates unfinished work. Never accept another session's sign-in result. An abandoned attempt must never indefinitely block a new one.
- **FR-003** Display the verified account, load its available models, and require a valid selection before applying. Clear stale choices when the account changes. Support changing account, disconnecting, and returning after restart. Separate saved credentials by local installation, Ada account and verified ChatGPT registration. Signing out of Ada hides and disables access until the same owner signs in again.
- **FR-004** Explain plan usage on first connection. Show **Using ChatGPT plan** and **Manage usage** near the active composer. Distinguish an exhausted allowance from temporary throttling. Require an explicit user choice to use any other billing source.
- **FR-005** Respect current editor tool permissions, validation, cancellation and Undo. Send the necessary conversation, supported attachments and approved tool results to OpenAI. Block unsupported inputs before sending. Keep existing project and chat persistence rules. Never spend the plan on background completions or sign-in checks.
- **FR-006** Protect credentials on the development machine. Prevent exposure to other accounts, browser application storage, projects, logs, analytics, generated assets, exports or Ada Cloud. Reject expired, replayed or mismatched authorization responses. Stop pending work and remove local tokens on disconnect, reporting any unconfirmed remote sign-out.
- **FR-007** Provide English and Russian labels, visible keyboard focus, accessible status changes, 44 px minimum targets, readable wrapping and a clear way to recover after failure. Focus returns to a useful control after authorization, cancellation and dismissal.

### Key Entities

A **local installation** has a persistent opaque host identity. An **attempt** belongs to a verified Ada account and session and expires after five minutes. A **registration** identifies a ChatGPT account and workspace authorized for this app. A **connection** selects one verified registration for an Ada account, with a new opaque identifier on replacement. A **turn** is bound to the current account, connection and model.

## Success Criteria

### Measurable Outcomes

- **SC-001** All three Codex conditions in story 1 reach a usable model list. A restart restores a valid connection without another consent prompt. Cancelling and immediately retrying works even with an abandoned attempt in another tab.
- **SC-002** A full two-turn example completes with exactly one approved edit. Denial, cancellation before approval and stale replies produce zero edits. Limits, interrupted responses and failures produce zero fallback requests and zero Ada charges.
- **SC-003** In two-account and competing-tab tests, no other owner can view, use, cancel or replace someone's connection. No sign-in secrets appear in captured application traffic to Ada Cloud, browser storage, logs or exports. Disconnect blocks the next turn.
- **SC-004** At 360 px and desktop widths in both languages, all controls remain reachable with keyboard, pointer and touch at normal and enlarged text sizes. No overlapping or clipped labels. Existing provider and hosted capability tests still pass.

## Assumptions

Playground and the browser run on the same development machine, including Windows with a reachable WSL loopback server. The developer has a local Ada session, internet access and an eligible ChatGPT account. OpenAI controls plan eligibility and limits. New hosted service access, a new pricing tier, image generation, autocomplete and migration of Codex credentials are outside scope.

## AdaEngine Design

### Scope and ownership

Extend the WebUI assistant described in [036](../036-web-codex-device-login/spec.md) and [056](../056-playground-assistant-endpoints/spec.md) alongside the existing [hosted plan contract](../022-chatgpt-plan-studio/spec.md). Keep the latter's deployment gate intact. Use the local development edge in `Editor/WebUI/scripts/dev-cloud.py` and the existing WebUI plan settings, chat and agent boundaries. Advertise the local capability through authenticated Studio configuration. Serve plan operations locally before proxy dispatch and compose the provider list with the existing Cloud and optional Codex catalogs. No local credential or plan request may fall through to a Cloud route.

The [Pi reference](https://github.com/earendil-works/pi/blob/8da141c2ad8f9e9b5e9d3e42d78c4ed90c4fe125/packages/ai/src/auth/oauth/openai-chatgpt.ts) demonstrates direct sign-in. Direct requests remove the dependency on a shared CLI login. A browser-only token store would expose renewable credentials to the application. The local edge owns credentials and inference. Hosted identity verification alone grants no plan access.

### Authorization and recovery

Follow [OpenAI registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [session guidance](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions). Start new registrations with `client_id=dynamic_agent_client`, the name Ada Playground and a stable opaque `ext_agent_host_id`. Bind an available loopback port on `127.0.0.1` before redirecting, keeping the callback path fixed. Avoid a dependency on port 1455. Use authorization code with PKCE S256, fresh state and nonce, the documented scopes and API resource. Use the issued client ID for exchange, subsequent authorization and refresh. Validate issuer, signature, audience, expiry, nonce, returning identity and granted `chatgpt.tokens.use.direct` permission. Never use a client secret or Pi's identity.

Require a verified Ada session and exact origin for mutations. Give the popup a single-use same-origin launch URL. Verify callback state separately from Ada cookies. Commit only through the initiating live session and current attempt. Expire orphaned listeners and reject replay, wrong host, stale connections and cross-account requests. A fresh attempt can supersede an abandoned one for that session. Serialize competing commits and rotating refreshes per registration. Keep protected owner-only local state outside served and project paths, use atomic replacement and fail closed on unsafe storage. Suppress sensitive URLs and payloads in diagnostics. Attempt revocation on disconnect before clearing tokens. Retain the host and account registration mapping for reauthorization.

### Models and assistant turns

Use the [account catalog and Responses API](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). Preserve listed model order and identifiers and filter for supported capabilities. A listing is no guarantee of successful inference. Verify owner, connection and selected model at each step. Respect [preview limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), including streaming, disabled storage, explicit history, instructions and namespaced function tools. Translate events to the existing WebUI stream. Require successful completion, bound time and payloads and propagate cancellation. Never replay partially executed tools. Browser tools retain all authority over editor changes.

### Visual and verification

[Preview 1](preview.html) uses the Playground settings layout and compact grouped controls familiar from IntelliJ IDEA. Use the existing language control, segmented selection, native model picker, focus styles and modal. Keep a single sign-in action before connection and hide redundant provider selection for the local plan. Stack controls where necessary. Follow [usage guidance](https://developers.openai.com/siwc/ui-ux-guidelines). Footer controls and sample data belong only to the preview.

Exercise the real loopback handler with controlled identity, authorization, catalog and streamed responses, including an occupied port, restart, concurrency and credential isolation. Verify in a desktop browser including Windows to WSL, normal and narrow layouts, focus, hover, pressed, disabled, selected, loading and error states. Distinguish fixtures from any explicitly authorized live check that uses plan allowance.

### User documentation

Update [Studio Web Development](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWebDevelopment.md) and [Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) through their existing [AdaEngine Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) entries. Explain launch requirements, sign-in, data destinations, model choice, plan limits, cancellation, disconnect, WSL troubleshooting and the independent CLI option. Run the cube and Undo example, WebUI tests, localization and build, DocC navigation and offline guide checks. Keep the editor browser guide aligned.
