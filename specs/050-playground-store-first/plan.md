# Plan — Store-first Playground

## Summary
Use the approved public CC0 selection as a versioned offline Store snapshot. Validate and publish only indexed assets with immutable names under the WebUI origin. One browser selection path serves accelerated and ordinary new 3D authoring. Stage referenced assets and provenance before a single project commit. The website and Cloud need no new credentials or schema. There is no live cross-origin Store download in Play.

## Technical Context
Editor/WebUI owns build-time validation, the local index, model roles and the existing runAgent transaction. Treat the archive as untrusted. Validate pinned sizes, paths, format, digest, rig clips and dependencies. Provide versioned fetch caching, cancellation, project budget enforcement and explicit gap handling. Do not fetch a whole pack during a turn. Use authoringEdit for atomic preflight and existing permissions. Build time conversion of incompatible formats must keep provenance.

## Constitution Check
Approved d126661a. Use Red, Green and Refactor for Store lookup and use. Preserve previous work, avoid publishing and never attribute live evidence to fixtures.

## Project Structure
- Editor/WebUI/assets/quest, scripts/store-pack.mjs and scripts/build.mjs own the snapshot and same-origin assets.
- Editor/WebUI/src/quest-store.js, agent.js, agent-tools.js and quest.js select roles and commit with safeguards.
- Editor/WebUI/src/quest-models.js, quest-scene.js, quest-hud.js, quest-audio.js and assets/quest/Adventure.ada compose visuals, events, audio and input.
- Editor/WebUI/test covers real selection, import, rejected content and ZIP recovery.

## Complexity Tracking
Reuse the established tool contract and local static host. No provider change, new network service, editor UI or package dependency.

## AdaEngine Validation
Run web lint, build, localization, tests and a real browser Player smoke. Check six exports and reopening, clips, audio and HUD. Record missing live evidence for SC-004. Update Documentation/Designs/browser-3d-starter.md, Editor/Documentation/AgentAutonomy.md and Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md linked from AdaEngine.md. Check the firefly walkthrough, DocC, navigation and offline snapshot. Independent Ada review before closure.
