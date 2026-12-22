# Implementation consistency review

- The local loopback edge owns authorization and retains the Codex process through
  completion. Identity validates the access token before the edge reads its stable
  session identifier. The attempt is session-scoped, and the resulting provider is
  account-scoped.
- Settings can start, cancel, retry and select models through the edge without reload.
  The pending public code, official verification link and error states have bounded
  lifetimes and localized controls.
- The plan covers all functional requirements and maps them to tasks and validation.
  The Studio Web guide already links to the article maintained by this change.
- **Result**: ready
