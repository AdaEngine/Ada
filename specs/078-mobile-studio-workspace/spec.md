# Feature Specification: Ada Studio mobile workspace

**Feature Branch**: `codex/mobile-studio-workspace`

**Created**: 2026-12-28

**Status**: Draft for design approval · Improvement

**Input**: Bring the approved black Liquid Glass mobile Studio designs to the native project library, scene editor, Ada AI, files and game preview. Adapt them to rotation and iPhone Duo poses.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Open a project and edit its scene (Priority: P1)

**Why this priority**: A creator should be able to go from a project card to a precise edit with the scene in view.

**Independent Test**: Open a saved project with a scene and two entities. Select an entity, edit Position X, undo, redo and reopen the project.

**Acceptance Scenarios**:

1. Given a library with recent previews, when the creator searches by name or opens a card, the matching project opens with its own artwork, title and editable entry scene. The library offers Create Game, settings and a separate Community destination.
2. Given an editable scene, when a creator selects an entity in the viewport or tree, the selection and available tools agree. The Properties tab shows its position, rotation and scale. Committing a valid value updates the viewport and saved document. Undo and redo act on the same document.
3. Given a project with an unavailable scene, when the creator opens it, Studio explains the problem and offers Ada AI and Files. Opening an existing project must never replace a missing or unreadable user scene with sample content.

### User Story 2 - Continue across screen sizes (Priority: P1)

**Why this priority**: A creator can turn or unfold the phone while editing or composing a request.

**Independent Test**: Select the second entity, make an edit, start a message with an attachment, rotate both ways, unfold, partially fold and close. Check the original session, draft and edit history.

**Acceptance Scenarios**:

1. Given a phone in portrait, when the editor opens, the viewport sits above a switchable hierarchy and properties panel. In landscape the panel moves beside the viewport when both fit. Moving between layouts preserves selection, undo, camera framing, scroll position and in-progress input.
2. Given a wide open Duo, when the creator opens Ada AI, the scene or game remains visible on the left with the conversation and composer on the right. Files can replace the left view. Scene tools can replace chat on the right. The outer display uses a single workspace and side navigation.
3. Given a horizontal fold, when the creator types, the conversation or tools occupy the upper pane and the viewport occupies the lower pane. Keep controls clear of the fold, keyboard, camera and system gestures. A keyboard appearance alone must never change the pose.

### User Story 3 - Work with Ada AI and test the game (Priority: P2)

**Why this priority**: Creators need to inspect actual changes and test the project without losing their place.

**Independent Test**: Open a scene from Files, inspect a script, return to a conversation, launch Play and close it.

**Acceptance Scenarios**:

1. Given a conversation, when a creator switches between Ada AI, Files and Scene, the same project session and unsent prompt survive. Available file references open their real project files. Show actual tool results, permissions, progress, cancellation and errors.
2. Given a saved project, when Play succeeds, Studio presents the game with restart, pause/resume, feedback and close actions. Closing restores the originating editor context. An unsuccessful save or build reports its cause and lets the creator recover.

### Edge Cases

- Cover an empty library, no search matches, missing previews, duplicate names, long paths, 2D and 3D scenes, empty selection, read-only content and an entity removed during inspection.
- Keep an incomplete or invalid number editable. Prevent invalid commits and report failed saves. Reconcile concurrent project changes before writing over a newer revision.
- Preserve access to sessions, provider choice, voice, attachments, credits, project settings, publishing and feedback. Keep pending permissions and agent output isolated to their project.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Show the latest available project prominently and remaining projects in a compact grid with real preview fallbacks. Support search, creation and existing project actions. Preserve independent Studio and Community navigation histories.
- **FR-002**: Resolve the configured scene on project entry. Follow explicit file, notification and conversation destinations first. Use the actual filename and support existing scene formats. A project without an editable entry opens in the assistant with access to Files.
- **FR-003**: Provide Ada AI, Files, Scene and Play from the workspace. Separate authoring from game execution. Retain the embedded Duo game preview, restart and full-screen controls. Launch the saved project through Play. Changing layout alone must never build a second runtime, duplicate a submission or discard work.
- **FR-004**: Use one selection and edit history per open scene for hierarchy, transform controls and the viewport. Offer move, rotate, scale, selection focus and undo/redo where supported. Show the applicable axes with inline letter and color cues. Keep existing hierarchy and prefab operations reachable.
- **FR-005**: Choose bottom or side controls and one or two panes from available content bounds, active fold margins and safe areas. Support both landscape directions and a compact fallback. Keep the primary action and focused field reachable while resizing or typing.
- **FR-006**: Apply black mobile backgrounds, legible translucent controls, restrained edge highlights, blue accents for editor tools and white text carets. Use Studio's logo, typography, Material symbols and theme roles. Maintain an opaque accessible fallback, visible keyboard focus, pressed, selected and disabled states, reduced motion and English/Russian labels. Each independent touch target must be at least 44 × 44 pt.
- **FR-007**: Use real project, chat and runtime data. Retain existing authorization, storage and publishing boundaries. Keep user projects, prompts and attachments private across project changes.
- **FR-008**: For bottom navigation in the library and workspace, center the existing destinations on black. Show a white icon in a short charcoal capsule for the selected tab. Inactive icons are gray directly on black. Keep labels available to assistive technology, on hover and on touch and hold. Releasing a held icon dismisses the label and preserves selection. This treatment applies only to the bottom row.

### Key Entities

A project owns its files, entry scene, preview and sessions. A scene document owns entity identities and history. The workspace retains the active document, selection, conversation, draft and presentation. A running game has its own lifecycle.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: One tap on an existing project with a valid entry opens its scene. A selection made in either view can be edited, undone, redone and recovered after reopening.
- **SC-002**: Across portrait, both landscapes, closed Duo, open Duo in both orientations and tabletop, the same project, entity, edit history and draft survive every transition. Observe zero duplicate submissions and zero changes to scene contents caused by rotation alone.
- **SC-003**: In English and Russian, creators can reach all four workspace actions, commit numeric edits and dismiss the keyboard with zero overlapping touch targets or obscured active controls. Check larger text, compact widths, missing content, error recovery and reduced motion. Tap each bottom icon to open its destination, then hold another to read its localized name without switching tabs.
- **SC-004**: Verify the walkthrough on rendered native surfaces and supply comparable screenshots for each supported layout. Verify pause, resume, restart, feedback and return from Play using a real project.

## Assumptions

The redesign targets the shared phone workspace on iOS and Android, including iPhone Duo. Check compatibility of the iPad Mobile Agent entry. The full iPad, desktop and browser editors, cloud protocols, game content and file formats are outside the redesign. The prototype's sample game, example replies, device selector and storyboard are presentation aids.

## AdaEngine Design

### Visual baseline and decision

The user approved the mobile and Duo proposals in the design conversation on 2026-12-28. The captures incorporate the subsequent bottom navigation refinement requested in the marked reference. The side rail and in-panel switches retain their original treatment.

- [Library, scene and Ada AI](visuals/storyboard.png)
- [Landscape hierarchy](visuals/landscape-scene.png) · [Landscape properties](visuals/landscape-inspector.png)
- [Duo outer display](visuals/folded-scene.png) · [Open landscape](visuals/duo-chat.png) · [Open portrait](visuals/tall-chat.png) · [Tabletop](visuals/desk-chat.png)

This revision supersedes the compact appearance restriction in the [October Duo decision](../../Editor/Documentation/Design/iPhoneDuo/adaptive-workspace-2026-10-13-notes.txt). Keep its continuity and hinge requirements. Direct scene entry replaces the previous assistant-first default for editable projects. A persistent switchable panel avoids covering the scene with a separate inspector and keeps narrow devices usable. Full-screen Play remains an explicit action.

### Ownership and compatibility

Mobile Studio owns navigation and presentation. The scene workbench owns document edits, validation, history and saving. The existing player and agent own execution and permissions. Reuse shared adaptive layout and glass controls. Scope new appearance roles to mobile. Record the revised rules alongside the existing Duo decision and the mobile editor guide when implementing.

### User documentation

For mobile creators, add `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileWorkspace.md`, linked from `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Articles/Studio/StudioGuide.md` in that catalog. Walk through opening a project, editing a transform, rotating, consulting Ada AI and returning from Play. Check the example against a saved project, build DocC, verify guide links with `python3 scripts/check-docc-guides.py` and refresh and verify applicable offline content using `python3 Editor/scripts/update-offline-documentation.py --check` after generation.
