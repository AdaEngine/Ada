# Web Codex device sign-in implementation plan

The loopback edge advertises whether Codex is installed. It keeps a single device
authorization attempt in memory and scopes its API to the verified Identity session
and local origin. A dedicated worker uses the Codex app-server protocol, drops the
display code on terminal states, verifies the account and model catalog after
completion, and publishes the provider with a durable account association. Existing
CLI preferences and the hosted ChatGPT plan remain supported.

The Your assistant dialog starts and polls the attempt, offers copy and verification
actions, cancels on dismissal, and selects Local Codex upon successful authorization.
The existing Studio styles and locale catalog cover the connected, waiting, and
recoverable states. The Studio Web Development article, linked by Studio Web, documents
eligibility, use, and recovery.

Validation covers the lifecycle, session and origin admission, concurrent requests,
provider ownership and restored preferences, browser cancellation and model selection,
localization, and the production frontend build. Exercise the test server with real
Identity and Codex sign-in initiation, and simulate a successful app-server notification
for reproducible completion coverage. Inspect the rendered flow in both interface
languages and narrow layouts, then submit it for independent review.
