# Implementation Plan — One-prompt 3D games

## Summary
Use a parameterized browser example from the first Build turn. The model chooses a bounded combination of gameplay, layout, objective, setting and language. The browser builds the portable content locally. Preserve normal authoring for incompatible requests.

## Technical Context
Editor/WebUI owns the agent and project transaction. Existing grouped and legacy read/apply example schemas accept string IDs. Generate content only for a newly created pristine 3D starter in the originating turn, with the read recipe and document generation checked at commit. Use the existing approval path, schema preflight and Undo. Keep the full tool catalog available. Require a live Play check and bound corrective work. No new dependencies, Cloud contract changes or Studio controls.

## Constitution Check
Approved spec f35f2faf. Follow TDD on production dispatch and project output. Do not equate synthetic responses or source validation with live qualification. Preserve explicit instructions, unsupported requests, and asset rights.

## Project Structure
- Editor/WebUI/src/agent.js and a scoped example adapter handle routing and lifecycle (FR-001–006).
- Browser content generators own editable scene, assets and HUD. Bundle AdaScript gameplay sources with web resources. Use the starter rig, real landing surfaces, event-driven effects, synthesized music and game-state UI (FR-003, FR-007–010).
- Editor/WebUI/test checks both protocols, transactions and project portability. See contracts/recipe.md, data-model.md and quickstart.md.

## Complexity Tracking
Keep project compilation in the existing Player. Shared browser geometry and sound building blocks reduce model output and avoid a second runtime. No evaluation-specific routing.

## AdaEngine Validation
Run runner TDD and WebUI tests, localization and build with the sibling panels. Exercise isolated browser WASM builds. Record live baseline and candidate under SC-001–005 including blocked evidence. Update Documentation/Designs/browser-3d-starter.md, Editor/Documentation/AgentAutonomy.md and StudioWeb.md under Sources/AdaEngine/AdaEngine.docc/Articles/Studio. Check AdaEngine.md Topics, guide links, firefly walkthrough, offline regeneration/check and DocC build. Converge, validate for review and obtain independent review before Done.
