# ChatGPT plan implementation

## Local delivery

Ada Cloud owns the provider connection, authorization attempt, and credentials. Studio consumes a capability-gated Cloud contract. Keep third-party OAuth secrets, tokens, scope strings, and partner endpoints out of both clients. Run the same production client paths against fixture responses before enabling the capability in any deployment.

- Browser Studio obtains the capability from the existing studio config and adds an explicit provider mode, isolated from the local Codex, BYOK, and Ada wallet modes. Use a separate authorization window so the project and composer remain mounted. Refresh status when authorization returns; bind every response to the initiating Cloud account.
- Mobile Studio obtains capabilities and safe connection metadata through the existing authenticated Cloud request path. Isolate the start/return/redeem flow from Device Code. Validate HTTPS return and launch addresses before using them.
- Use the existing tool dispatch and streaming contracts. Require an authenticated Cloud account, active plan permission, and a server-advertised model. Generation through the ChatGPT plan cannot invoke the Ada wallet or use BYOK credentials.
- The Cloud adapter owns protected storage, expiry, attempt binding and replay prevention, grant renewal, revocation and settlement. Model access and hosted billing require the actual partner contract before they can be verified.

## Local Cloud interface

Paths below are an internal Ada Cloud client contract exercised with fixtures. Unknown capability and unsupported servers fail closed.

| Endpoint | Client contract |
| --- | --- |
| GET /v1/ai/chatgpt-plan | Authenticated status, Ada account ID, opaque connection ID when connected, and optional ChatGPT account label; no provider credentials. A missing route disables mobile entry. |
| POST /v1/ai/chatgpt-plan/attempts | Start an attempt for web, ios or android; return the Ada account ID, a bounded attempt identifier, and an HTTPS authorization URL on the configured Cloud origin. |
| POST /v1/ai/chatgpt-plan/attempts/{id}/redeem | Mobile only; the same initiating Cloud session redeems the short-lived return code. |
| GET /v1/ai/chatgpt-plan/attempts/{id} | Poll the web attempt for pending, complete, or cancelled and return the authenticated Ada account ID without any credentials. |
| DELETE /v1/ai/chatgpt-plan/attempts/{id} | Cancel an unfinished attempt. |
| DELETE /v1/ai/chatgpt-plan | Invalidate the current connection. |
| POST /v1/ai/chatgpt-plan/generate | Both clients use the normalized Cloud stream envelope on a separate route so older servers cannot fall back to Ada or BYOK. |

Web POST and DELETE requests for attempts, disconnect, and generation carry the expected Ada account ID. The backend must compare it with the authenticated cookie account before acting. Each generation round also carries the opaque connection ID observed at admission. Reject a prior ID after replacement or disconnect. Return the plan model catalog through the existing authenticated providers route after consent.

The two HTTPS Cloud hosts in the Android manifest both need matching Digital Asset Links for Android API 29–30. Verify the signed Apple application and corresponding app-site-association records for both iOS domains.

## Ownership and checks

Web changes are in provider settings, the Studio model, assistant dialogs, and the existing agent admission path. Mobile changes are in the agent settings and a small shared Cloud connection model. Shared EN/RU strings live in the existing native catalogs. Tests exercise routing isolation, account switching, stale replies, cancellation, trusted URLs, and retry. Validate the web suite, localization, and browser layout; validate native model/callback code with Swift tests and queue iOS and Android platform checks through bq when available.

Update the Mobile Agent Tools and Studio Web guides and link them from the editor docs. Describe the local fixture separately from partner validation. Keep production capability disabled until the Cloud service and OpenAI staging flow satisfy the approved acceptance scenarios.
