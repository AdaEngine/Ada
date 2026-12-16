# Scene hierarchy component search

- **Work item** `037-hierarchy-component-search`
- **Created** 2026-12-16
- **Status** Draft for design approval

## User Scenarios & Testing

### Find the object by what it does (P1)

A scene author wants to edit a sprite or a decal on an object whose scene name they do not remember. They type `sprite`, `decal`, or the equivalent terms in Russian in Hierarchy, see which component matched, and select the owning entity to inspect it.

1. Given an entity called `Flags` with `Sprite` and an unrelated entity called `Sprite Notes`, typing `sprite` shows both. The `Flags` row identifies `Sprite` as the reason it matched.
2. Given a collapsed `Courtyard` with a child called `South Wall` that owns `Decal3DSource`, typing the Russian singular term for decal shows the child under its parent in the Russian UI. Selecting the child opens its existing Inspector, where the author can edit Decals.
3. Given an entity with a project-defined component such as `Game.FootstepEmitter`, a search for `footstep` can find it by its type name. A search for an unrelated asset path stored inside the component payload yields no match from that payload.

### Browse the components used by this scene (P1)

A scene author opens **Components** beside the existing search field to see component types actually attached to entities in the current scene. They can browse the choices or narrow them by typing, then choose one type to show the entities that have it. The selected type stays visible and can be cleared independently of the text.

1. Given `Sprite`, `Sprite Animator`, and `Decals` in the scene, choosing **Sprite** shows entities with that exact type. An entity with `Sprite Animator` alone and the entity named `Sprite Notes` are excluded unless they are displayed as ancestors of matches.
2. Given an active **Decals** filter and `south` in the search field, only entities that pass both conditions match. Clearing the text returns all entities with **Decals**. Clearing the final filter returns the tree to its saved expansion state.
3. Given a component added or removed through the existing authoring path, the tree and picker reflect the edited scene. If the last instance of the selected type is removed, the active filter remains visible and the tree shows an empty state until the filter is cleared or the type returns.

## Requirements

- **FR-001** The search field MUST match a case-insensitive substring in the entity name or its attached component types. Match type identifiers and the English and current localized authoring labels. For Decals, include the specialist Inspector label and its singular English and Russian forms. Whitespace-only input is equivalent to clearing the text.
- **FR-002** The component picker MUST list distinct types present in the authored scene, including types on disabled entities and descendants of collapsed branches. Use existing Inspector labels when known and the short type name as fallback. When labels collide, show a stable type qualifier so each choice is identifiable.
- **FR-003** A chosen type MUST match by exact type identity and combine with the text query using AND. Where a text match comes only from component types, the result MUST show a matching component label. In exact-filter mode the visible filter already identifies the required type. The label MUST stay legible in a narrow panel, using a second line when required.
- **FR-004** Filtering MUST preserve scene order and keep the ancestors of every direct match visible. Rows retained solely for context MUST remain distinguishable from direct component results. Clearing both inputs MUST restore the saved expansion state. Filtering changes transient panel state only and keeps entity selection connected to the usual Inspector. Reset the chosen type when changing the scene.
- **FR-005** The picker MUST support browsing, typing, keyboard navigation, selection, dismissal, and focus return. Provide a disabled control for an unavailable scene or scene without types, a picker empty state for unmatched component text, and a tree empty state for an active query with zero matches. Support English and Russian, narrow widths, the Studio caret and focus treatments, and at least 44 pt hit targets on touch surfaces.
- **FR-006** Search MUST use the component types attached in the scene document. Runtime-generated entities, component payload fields, asset names, and individual decals within `Decal3DSource` are outside the search scope. Searching must not require decoding component payloads or querying a running ECS world.

## Success Criteria

- **SC-001** In a fixture with a sprite entity, a name-only sprite match, a sprite animator, and a decal-bearing child under a collapsed group, direct text search and exact type selection produce the expected independent result sets. Each result can open the same Inspector it opens from the unfiltered tree.
- **SC-002** English and Russian flows cover discovering and clearing a type, reading the reason for a match, and recovering from zero matches. Verify the default, focused, hovered, pressed, open, selected, disabled, and empty states on supported input paths, including a narrow desktop panel and a touch layout.
- **SC-003** Searching, selecting a type, and clearing all criteria preserve document contents, undo history, and saved expansion. Add, remove, undo, redo, and switch scene while filtered to verify the picker and results stay in sync.

## Assumptions

- The requested surface is the native AdaUI scene hierarchy shown in the screenshot. Shared scene hierarchy consumers inherit the behavior, including the native mobile and spatial layouts that use it. The separate browser workspace is outside this iteration.
- Easy discovery and one exact type filter cover this workflow. Advanced query syntax and runtime entity inspection can be designed independently.

## AdaEngine Design

The [Studio compact workspace design](../../Documentation/Designs/studio-compact-workspace.md) governs panel geometry. The [scene hierarchy guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioInspectorGroups.md) documents the current name search and ancestor behavior. This work extends that search in the native scene hierarchy. Ownership stays with Studio's authored scene hierarchy and its existing component and Inspector labels.

Place the component picker beside the search field. Use the shared Studio dropdown and search controls with a localized accessible name and tooltip for its compact icon. While a type is selected, show its name and a clear action below the field. Visually identify text-only component matches next to the named entity where space allows. Preserve the existing entity row, visibility action, and selection highlight. Unity's [Hierarchy component filter and type menu](https://docs.unity.com/en-us/engine/7000.0/manual/whats-new/unity66#improved-entities-support-in-the-hierarchy-window) inform the two entry points. The existing Ada Studio panel and theme govern the styling. A syntax-first filter would require knowing a query operator and a type name, so direct search and browsing are the primary interactions.

[Rendered proposal](proposal.png) shows the default desktop panel, the open component picker, and a narrow touch layout with the exact filter applied. Object names and component distribution in the mockup are illustrative. Visual approval is part of this design's approval.

### User documentation

Update [Inspector groups and scene hierarchy](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioInspectorGroups.md) for scene authors. Its existing [DocC Topics entry](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and offline Studio article provide navigation. Explain entity names, partial component labels, exact type selection, total clearing, and decals attached to a surface owner. Walk through the sprite and wall examples from the acceptance fixture in the editor. Verify the DocC article and its Topics link, regenerate and check the offline catalog, and run the DocC guide checks.
