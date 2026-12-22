# Playground assistant connections

**Work item** `056-playground-assistant-endpoints` · **Created** 2026-12-22 · **Status** Draft for approval

[Interactive visual proposal, revision 1](preview.html). The preview uses simulated accounts, models and responses. Its footer controls belong only to the preview.

## User Scenarios & Testing

### 1. Connect a company gateway (P1)

A developer opens **Your assistant → Your API key**, selects the OpenAI or Anthropic format, supplies the gateway's versioned API base URL and key, then chooses **Test connection**. They see a model selector only after the gateway returns a usable catalog. They explicitly choose a model and press **Continue**. This makes an existing company subscription usable without guessing a deployment name.

**Independent test.** With a compatible gateway that lists two models, verify the form starts with no catalog. Check that the selected model receives the first prompt and completes one approved editor tool round trip.

### 2. Connect Codex in the same place (P1)

In an environment that supports local Codex, choose **Your API key → Provider → Codex**. The device sign-in action replaces the endpoint form. A connected user sees available Codex models. No API key or connection test is required for Codex.

**Independent test.** Check disconnected, pending, cancelled, connected and unavailable states. There is no separate Codex action above the tabs or duplicate top-level Codex mode. Preserve the existing hosted ChatGPT plan gate and Ada AI billing.

### 3. Correct settings and navigate the form (P1)

An invalid key or empty list leaves the model field hidden and offers a retry. Change a successful connection's URL, format or key and the previous catalog immediately disappears. Changing the destination clears the key before it could be sent to a new host.

**Independent test.** Switch providers during a slow test and verify its eventual result cannot populate the new form. Check English and Russian at normal and narrow widths, keyboard navigation, focus, pointer feedback and touch.

### Edge Cases

Cover malformed or untrusted URLs, redirects, an expired Ada session, access denial, timeouts, browser network restrictions, rate limits, invalid and empty catalogs, duplicate IDs, pagination, long labels, non-chat models, missing tool support and cancelled requests. A successful catalog read verifies listing access only. Report generation failures independently and allow changing models.

## Requirements

- **FR-001** Keep the language control and existing Ada AI selection. Group compatible endpoints and available local Codex under Your API key. Keep provider credentials and model lists isolated. Preserve separately authorized ChatGPT plan access.
- **FR-002** Require a versioned API base and masked key before testing an endpoint. Preserve path prefixes, normalize trailing slashes and avoid duplicating the version. Support OpenAI-compatible Chat Completions and Anthropic-compatible Messages with their respective authentication and model listing conventions.
- **FR-003** Test only on explicit action. Fetch the authenticated model list without a paid generation request. Show progress, cancellation, retry and localized failures. Bound response size, pagination and time. Reject malformed entries and deduplicate IDs. Hide the selector until a successful nonempty result and require an explicit choice.
- **FR-004** Continue applies a verified selection. Dismissing abandons drafts and late responses. Changes to credentials or provider invalidate the test. Clear tab-only credentials on account change or logout. Do not write credentials to logs, project history, analytics, local storage or exports.
- **FR-005** Send discovery and custom model requests directly from the browser to the chosen trusted HTTPS base. Omit cookies and referrers, reject redirects, embedded credentials, query strings and fragments. Never forward a user-supplied target through Ada Cloud or silently fall back to another provider. Show a useful browser-access explanation on network failure. Keep the existing approved editor tools, confirmation rules, cancellation and streamed response behavior.
- **FR-006** Use the existing Playground select disclosure with a 16 px right inset and 46 px reserved text space for all assistant selects. Keep native menus, clear focus, dark input surfaces, white carets, keyboard navigation and 44 px touch targets. Long translated labels must remain readable.

## Key Entities

A draft contains the chosen provider and its transient input. A tested catalog belongs only to that draft and signed-in account. The active connection contains the confirmed provider and selected model. Catalog IDs and model responses are untrusted.

## Success Criteria

- **SC-001** Both gateway formats complete discovery, explicit selection and a streamed tool-assisted turn in independent controlled fixtures. No generation occurs during the test.
- **SC-002** All failed, cancelled and superseded attempts leave zero stale selectable models. Custom credentials reach only the requested destination. No request debits Ada AI for a custom connection.
- **SC-003** Codex sign-in appears once inside the provider selection when available. It never prompts for a key. Ada AI models never appear as an untested endpoint catalog.
- **SC-004** No clipped fields, overlapping chevrons or inaccessible actions in English or Russian at 360 px and desktop widths, including enlarged text.

## Assumptions

The gateway allows browser access from the Playground origin, including preflight for its authentication headers. Users have a key intended for this use. Private gateways reachable only via a VPN require the user's browser to have access. No remote proxy, persistent key vault, new Codex authorization method or change to native Studio is included.

## AdaEngine Design

This improvement extends the WebUI assistant settings and browser agent transport. Existing Ada Cloud routes use a fixed provider catalog. A direct, explicitly selected connection avoids forwarding an arbitrary corporate URL or API key to that gateway. Existing Ada workspace persistence still applies to project and chat data. This choice requires browser-compatible providers. Restrict any deployment policy changes to the WebUI and preserve Player isolation.

The visual follows the existing Playground modal, Games sort control and compact IDE settings grouping. The preview shows the default form, Codex, progress, failure, retry and selection, with a separate footer for demonstration. The previous Qwen default remains exclusive to Ada AI. Production must not include sample data or preview controls.

Update the existing [Studio Web guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) and verify its existing AdaEngine Topics navigation, localization and offline guide checks. Document a gateway example using a versioned base, retry and CORS troubleshooting, in-tab key handling, data destinations and Codex availability. Verify the example with a controlled browser gateway, run WebUI tests, localization, build and rendered interaction checks, then independent review.

