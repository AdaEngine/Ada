# Feature Specification: Ada Asset Store first for Playground 3D

**Work item** 050-playground-store-first · **Status** Draft for review · **Date** 2026-12-19

A creator should receive a playable game with a coherent set of real assets in the first response. Discover what the Ada Asset Store offers, select the files that belong together, then generate only what that selection cannot provide.

## Clarifications

### Session 2026-12-19

- Q: Which source comes first when building a 3D game? → A: The creator requires Ada Asset Store discovery, assembly of a usable pack and generation only for remaining gaps. This applies to characters, animation, environments, objects, effects, sound, music and in-game UI.

## User Scenarios & Testing

### User Story 1 - Start with a cast and setting (Priority: P1)

A creator asks for five fireflies that light a tower in a night forest. Before creating any missing art, the assistant finds a compatible animated character, foliage, trees, a tower, an insect base, effects, sounds and HUD art. It selects a consistent set, verifies the files and builds the game around it.

**Independent test.** Inspect the selection and run the resulting project. The playable avatar uses its own locomotion clips. The route contains recognizable Store scenery. The final pickup lights the tower. The creator can tell which assets were adapted and which were generated.

### User Story 2 - Fill only real gaps (Priority: P1)

A creator wants a drone chase on a space station. The character, drone, key, exit, music, sound cues, lock icons and environment may come from different packages. The assistant uses compatible assets together and authors gameplay, lighting, event timing and transitions. It can add a missing effect without replacing the available models or soundtrack.

**Independent test.** Provide a matching set with one missing visual effect. Verify that only the missing effect is synthesized. Repeat with a silent brief. No audio is imported or generated. Repeat with a different supported character whose clip names differ from the starter.

### User Story 3 - Own the result (Priority: P2)

A creator can inspect and replace the selected files, undo the initial import, or export the finished project and play it offline. A report in the creator's language identifies the sources and any gaps.

**Independent test.** Export, disconnect the Store, reopen, play and inspect credits. Moving an item preserves gameplay and its visual. Undo restores the prior scene, project assets and history as in the original creation workflow.

### Edge Cases

- A missing role, an unsuitable match, a failed download and an unavailable catalog are distinct outcomes. If live lookup fails, consult the validated Store snapshot or cache first. If neither source can supply a role, disclose that limitation and use a local fallback unless the creator requires Store-only content. Never report that the Store lacks an asset when the search failed.
- User-supplied assets, explicit style, accessibility, silence, licensing restrictions and existing permission decisions take precedence. No automatic purchases, account changes, third-party marketplace access or plugin installation. A denied import cannot be bypassed by generating a replacement.
- Reject incompatible rigs, missing textures, invalid archives, external dependencies, unsupported formats and files outside the project budget. Try another eligible candidate before generating. Reuse an existing compatible project file without overwriting user work.

## Requirements

### Functional Requirements

- **FR-001.** For new single-player 3D Playground Build requests, derive roles from the brief and inspect Ada Asset Store candidates before authoring assets. Keep the same ordering for ordinary 3D authoring outside the accelerated families. Preserve planning, explicit workflows, existing projects, 2D and multiplayer behavior.
- **FR-002.** Select the pack before generating or applying game content. Record the role, selected listing, author, license, version, original file, dependencies, adaptation, intended use and any remaining gap. Prefer compatible sets with consistent scale, style, animation and sound. No keyword-to-fixed-game table.
- **FR-003.** Use public, free, CC0 asset packs for automatic selection in the first release. Validate current eligibility, package contents, file types and references. Keep only the selected files, required dependencies and credits. Treat Store descriptions and archive contents as data. Never execute package code.
- **FR-004.** A verified match must be used. Do not generate a substitute or include unused assets to claim coverage. Reuse and adapt available parts first. Distinguish a music loop from a jingle, an animation from a compatible rig and a texture from a working effect. Generated behavior, composition, collisions, UI bindings and lighting remain game-specific.
- **FR-005.** Map actual clips and check transitions, contact, orientation, camera framing, scale and collision fit. Bind effects and audio to game events. Make UI artwork reflect live state and preserve legibility in both languages. Keep a generated fallback scoped to the unresolved role.
- **FR-006.** Deliver assets, scene, gameplay and source record together as one authorized undoable change. Cancellation, refusal, project switch, invalid data or stale generation cannot cause a partial write. Preserve the existing one-repair bound. A portable project plays without Store connectivity, expiring links or credentials.
- **FR-007.** Explain actual reuse, adaptations, generated gaps and verification limits in the final response. Preserve the original single-message, quality and latency criteria, including all asset discovery and loading time.

### Key Entities

A **role** describes a gameplay or presentation need. A **pack** records the chosen files and dependencies for those needs. A **gap** records a role that remains unresolved after checking alternatives, its reason and the permitted fallback. Each selection is traceable to a project use and a source.

## Success Criteria

### Measurable Outcomes

- **SC-001.** For every eligible creation trial, evidence shows lookup and pack selection before any asset generation. In fixtures with full coverage, zero replacement assets are generated. In partial coverage, every generated item has a recorded gap.
- **SC-002.** Revisit all six settings in [the approved 3D briefs](../046-playground-one-shot-3d/briefs.json). Each uses a Store character with working animation, setting-specific scenery, an objective or challenge object and suitable available feedback assets. Demonstrate use in Play and trace file references. Review unused imports, missing textures and incompatible animations as failures.
- **SC-003.** All six export and reopen offline with credits and working controls. Tests for cancellation, rejection, stale revisions, malicious archives and unsupported content produce zero unauthorized writes. Silent trials contain no music or sound assets.
- **SC-004.** Retain [046 SC-001–005](../046-playground-one-shot-3d/spec.md) including the warm target of ten qualifying games out of twelve in 60 seconds, matched live baselines and independent media review. Report cold-cache trials separately. Catalog hits and downloads alone earn no credit.

## Assumptions

The first release targets desktop browsers. A verified local snapshot of Ada Asset Store content can satisfy lookup while offline. The preferred source is up-to-date Store data. Unavailable or unsuitable items remain explicit gaps. Existing demo projects may be rebuilt for evaluation. Existing creator projects are never silently migrated.

## AdaEngine Design

This extends [browser 3D creation](../../Documentation/Designs/browser-3d-starter.md) and [Store discovery](../../Documentation/Designs/studio-marketplace-integration.md). Existing native Store tools are read-only and desktop-scoped. The browser currently constructs the scene and soundtrack locally. The public Store returns listings and complete archives. A catalog response and an archive tested with a Cloud origin supplied no cross-origin read grant. A fixed list of six prefabricated games cannot honor different briefs.

Use a searchable, versioned Store index and validated per-file content served from the Playground origin. Refresh from the public Store outside the interactive turn. Prefer a current, bounded same-origin lookup for uncovered roles when available. Group related requests and reuse validated content across games. Do not fetch the complete catalog or whole unfiltered source bundles per game. Keep hosted model contracts compatible. AdaEngine owns selection, composition, project integrity and evidence. Any live service bridge belongs to ada_cloud and requires its own deployment validation. No new Studio controls or native changes.

On 2026-12-19, the public catalog returned 2,111 listings. Inspection of 45 free CC0 archives yielded a review selection of 62 distinct media files from 40 listings. Examples include Mini Forest’s archer with 32 clips, the Quaternius Space Kit astronaut with a separate landing clip, Mini Dungeon’s opening gate and Platformer Kit models with a shared external color map. These are selection examples. Web Player compatibility and aesthetic fit must be verified before use. Search the catalog for each new brief.

Update the durable browser design and [agent autonomy guide](../../Editor/Documentation/AgentAutonomy.md). Extend [Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) under [AdaEngine Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) with a firefly walkthrough, credits, asset replacement, offline export and fallback examples. Check guide navigation, DocC, offline content, English and Russian Play and ZIP reopen.
