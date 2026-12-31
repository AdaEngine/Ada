# Implementation Plan: Cloud and Store in adastudio

## Summary

Extend the existing desktop CLI with Store transfers and integrate the platform Cloud session. Keep project asset commands unchanged.

## Technical Context

Swift 6.2 in AdaEditor. Studio's JSON report and diagnostics stay the terminal contract. Use public bounded transfers for downloads and account-scoped requests for publishing. Use Secret Service and the registered desktop callback on Linux.

## Constitution Check

The creator approved English revision e8b10e2473e12867af609564696bcdc878642a78e17b81ece21852bc7c92e1c1. Only terminal and account integration are in scope. Use Swift Testing, real files, isolated fixtures, no production test writes and independent review.

## Project Structure

1. EditorCLIInvocation and EditorCLI parse and route store operations. EditorCLIStore validates manifests, rights and paths, reports stable JSON results and safe diagnostics (FR-005–006).
2. Cloud account owns authentication, refresh, selected profile and server isolation. EditorLinuxCloudAuthentication provides protected credentials and PKCE callback handoff (FR-001).
3. Reuse EditorAssetStoreClient for bounded public downloads. EditorAssetStorePublishing validates media and archives, uploads using authorized endpoints and merges owned records before patching (FR-002–004).
4. Update StudioCLI.md, its StudioGuide entry, the durable CLI design and offline documentation. Verify a TinyASR download and sample manifests with the CLI.

## Complexity Tracking

The account server and Store are distinct trusted origins. Keep presigned storage separate and avoid retries for uncertain publication outcomes. Do not introduce a new cross-account token cache.

## AdaEngine Validation

Run Red → Green → Refactor in EditorCLIStoreTests, local fake HTTP endpoints and real ZIP fixtures. Check CLI help, execution, safe JSON, ownership and preserved metadata. Run DocC and offline checks. Stage sign-in separately per desktop and check the publish/update flow in a controlled environment. Record remaining platform gaps, contributor checks and independent review.
