# Implementation Plan: Playground Repository Projects

**Branch**: `codex/playground-repository-projects`
**Specification**: [spec.md](spec.md), approved revision `326225e82abef46ba053cb101eeedba77b026c885992b607e05f1750171e83eb`

## Summary

Add a GitHub repository workspace to Playground and retain the existing Cloud workspace entry point. The browser resolves one branch revision, fetches the portable project directly from GitHub, and opens it in the existing editor and Player. Branch drafts persist in browser storage. GitHub commits and draft PRs are explicit, separately reconciled actions.

## Technical Context

- React, ES modules, IndexedDB and the existing vanilla JavaScript Studio controller in `Editor/WebUI`. Reuse the shared portable file policy and isolated Player.
- GitHub REST API for repository metadata, Git trees and blobs, refs and draft PRs. Use GraphQL for an expected-head multi-file commit. Explicit provider URL allowlist, no token in cross-origin redirects, and revision data in browser routing fragments.
- Swift/Vapor Identity service in the `ada_cloud` checkout exchanges short-lived GitHub App authorization codes. Reuse existing origin validation, rate limiting, PKCE helpers and proxy routes. No project data enters the authorization endpoint.
- Windows host for headless Chromium and frontend checks. Exercise the browser path with provider fixtures, privacy request observations and real accessible public read if networking permits. A deployed GitHub App and writable authorized fixture are required for live private login and PR evidence.

## Constitution Check

Design and proposal approved before planning. Production entry points, scoped edits, real-path regression tests, Red–Green–Refactor evidence, rendered accessibility review, and independent review remain required. Browser and Cloud authentication inputs are untrusted. Keep source and auth on their respective transports. No provider SDK dependency is needed.

## Project Structure

- `Editor/WebUI/src/github-repository.js`: GitHub URLs, provider transport and pinned revision operations.
- `Editor/WebUI/src/repository-workspace.js`, `repository-drafts.js`, `repository-auth.js`: project operations, transactional local storage and memory-only GitHub authorization.
- `Editor/WebUI/src/studio.js`, `navigation.js`, `routes.js`, existing app and home shell: repository mode entry, safe leave and save, Player reuse, allowlisted repository fragment route.
- `Editor/WebUI/src/ui/repository.jsx` and `repository.css`: approved Open from repository form, branch selector, Changes, commit and draft PR forms.
- `ada_cloud/Sources/Identity`: authorization exchange only. The existing `/v1/auth/*` gateway handles its routing.
- `Editor/Documentation/StudioWeb.md` and `Editor/Documentation/EditorGuide.md`: user guide and navigation. Refresh offline documentation with the existing script and verify links.

## Design Details

The browser draft record includes a base revision, snapshot of the writable project, revision identifier and a recoverable draft copy on concurrency conflict. Serialize writes per editing session. Use an IndexedDB transaction for cross-tab compare-and-set. If the branch diverges, retain its draft and allow carrying it to a new branch at the draft's base. Diff the draft against the pinned baseline, preserve files outside the selected root, apply the expected-head check and reconcile ambiguous results before clearing local draft state.

Use the existing project change notification, but save repository data exclusively through the repository draft controller. Hide cloud-only commands in repository mode and guard router/service entry points against invoking them. Maintain source viewer status in English and Russian. Authenticate through a popup so existing editor state stays mounted. Close/reject the popup session on a mismatched origin, state, source or expired time limit. Do not retain token, code or verifier in repository metadata, URL history or the Player.

Read [provider research](research.md), [data model](data-model.md), [interface contract](contracts/repository.md) and [verification example](quickstart.md).

## Validation

Use focused test cases for provider paths, privacy transport, draft recovery, head races, runtime routing and auth. Run the entire browser test suite, build, localization and overflow/focus checks. Verify offline documentation. Record live and fixture outcomes separately. Verify Cloud route policy and build independently from AdaEngine. Review the final changes in a fresh context.
