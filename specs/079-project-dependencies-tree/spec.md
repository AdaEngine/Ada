# Feature Specification: Project Dependencies in the File Tree

- **Work item** `079-project-dependencies-tree`
- **Created** 2026-12-29
- **Status** Draft for approval
- **Input** Make installed project dependencies discoverable in Studio's file tree and explain how Ada's extension APIs compare with Godot add-ons.

## User Scenarios & Testing

### User Story 1 — Browse a library used by the game (P1)

As a Studio user, I can find installed AdaScript libraries alongside my project files and open their sources to see what the game imports.

**Why this priority.** The library manager lists packages, while the file tree currently skips the directory containing their sources.

**Independent test.** Open a project with an installed library that imports a second library and expand Dependencies in Files.

1. Given the two libraries, when I expand Dependencies, I see each library once by package ID, including the transitive dependency. I can expand directories matching the paths used in imports and open a source in the normal code workbench.
2. Given an opened dependency source, when I select Show Active File in Project, Studio reveals its row and expands the ancestors. The editor identifies the source as read-only. Save, rename, delete, new file and import actions cannot change managed folders or files.
3. Given a project folder also called Dependencies or Libraries, both sets of files remain reachable. Selecting an authored file still opens its editable tab.

### User Story 2 — Understand what is installed and recover missing files (P2)

As a Studio user, I can see dependency changes as I work and find the existing library controls if a downloaded source is missing.

**Why this priority.** The file tree should reflect what the game loads, including projects shared with just their lock file.

**Independent test.** Install a library, restore it, then remove it through Project Dependencies while the project's Files view is open.

1. Given a successful install, update, restore, or removal, when the operation completes, the tree reflects the new library set and available files. It preserves expansion for surviving package and folder paths. A failed operation leaves the prior tree intact.
2. Given a declared source absent from disk, when I browse Dependencies, I can see which package needs restoring and open Project Dependencies to use Restore Locked Libraries. Authored files remain available.
3. Given cached packages that are no longer in use, or a project with no libraries, when I open Files, cached packages are absent. An empty dependency set adds no branch.

### Edge Cases

- A valid lock with unavailable files still shows the affected libraries. Unavailable entries cannot open a different file or link target. A malformed lock shows a localized error and a route to the existing dependency manager while ordinary files remain browsable.
- After update or restore, an open read-only tab can only reveal and read the current source for the same package and path. When that source no longer exists, Studio indicates that it is unavailable and drops the stale reveal target.
- A project switch during a library operation cannot apply a stale tree snapshot to another project. Refresh and reload honor the current project's committed lock.

## Requirements

### Functional Requirements

- **FR-001.** Desktop Studio Files displays a collapsible **Dependencies** root after authored files when AdaScript libraries are in use. It lists the reachable direct and transitive libraries once, in package ID order, with their declared sources grouped by directory. The root starts collapsed and uses the existing expansion preferences.
- **FR-002.** Managed sources open in the normal workbench as read-only AdaScript documents. The tree preserves per-source identity and reveal behavior across refreshes and separates package items from authored rows. Managed paths cannot be used as destinations for ordinary file mutations.
- **FR-003.** Successful library operations update the tree in the active project without reopening it. The existing Refresh Project Files command also reloads the dependency view from disk. Failed operations preserve the committed view.
- **FR-004.** The branch and its package rows offer the existing Project Dependencies command for management. Missing or invalid local sources show a restore-needed state. A malformed lock shows a dependency error. Browsing and refreshing operate locally without installing packages or running their code.
- **FR-005.** Localize the branch, status and management command in English and Russian. Reuse the navigator's existing disclosure, selection, focus, hover, scroll and row sizing.

### Key Entities

- **Library dependency.** A package identified by its published ID and reachable from the project's locked roots.
- **Managed source.** A declared file belonging to a locked library. Its browse identity follows the package ID and source path through installation revisions.
- **Dependency branch.** A read-only view of the project's current libraries, with a shortcut to their management panel.

## Success Criteria

### Measurable Outcomes

- **SC-001.** A fixture with one direct and one transitive dependency shows two package rows and opens every declared local source read-only. A same-named authored row remains independently selectable and editable. A cached directory contributes zero rows.
- **SC-002.** Install, update, restore and remove produce the expected tree transition without restarting Studio. Restore retains expansion and opens the current source from a changed installation directory. Failed changes and operations completing after a project switch leave the visible project correct.
- **SC-003.** With missing files, bad paths, or an invalid lock, the affected dependency reports its status and authored file navigation still works. The file tree can open Project Dependencies to recover. Browsing causes zero downloads or package code execution.
- **SC-004.** Render and exercise collapsed, expanded, selected and recovery states in desktop Studio, including English and Russian, keyboard focus, and narrow and normal sidebar widths.

## Assumptions

- This improvement applies to the shared desktop Studio navigator on Windows, macOS and Linux, including Files view in a SwiftPM project that uses AdaScript libraries. SwiftPM package checkouts use their existing tooling. The web and mobile file browsers have separate workflows and are outside this improvement.
- The existing library manifest, pinned versions, project storage, runtime and build behavior define the scope. Editor extensions and native game extension design are independent of this work item.

## AdaEngine Design

### Current contract and ownership

AdaScript Libraries install declared `.ada` sources into immutable directories under `.ada/libraries/`. The validated `.ada/libraries.lock.json` declares the active graph. `AdaScriptLibraryLock.orderedLibraries()` already selects reachable entries, and compiler diagnostics already use `Libraries/<id>/<source-path>`. Studio's file tree excludes `.ada` and ordinarily exposes editable project paths. The Project Dependencies panel already owns install, restore and remove.

AdaEditor owns the tree projection and the workbench's managed-source behavior. Reuse the validated lock graph and path containment checks. Build from the declared file list, with no traversal of the library cache, and keep row and document identity separate from physical storage and authored paths. The normal project file index and asset discovery continue to use project-owned paths. Apply read-only policy in file commands as well as row actions. No compiler or plugin API changes are needed.

Showing `.ada` as a regular directory would expose unrelated data, obsolete caches and opaque installation IDs. The proposed branch reflects the active project graph and keeps package changes in the existing manager.

### Studio interaction proposal

Use the existing Files panel, folder icons, row indentation and disclosure. The root sits alongside the top-level project rows. Package names use the published ID, and selecting a file opens the source editor. The existing Project Dependencies command is available from the dependency context menu. A short localized status sits inside the affected package or branch when recovery is needed. The proposal shows the normal, selected, narrow Russian, and missing-source states using Studio's Open Sans, Material Symbols and editor theme.

![Collapsed, expanded, selected and restore-needed states in the Files panel](dependencies-tree-proposal.png)

Proposal SHA-256 `f5fdda65a14b536461e2ea5437dfce70312430d0bd74385788e6d1c0b57c4825`.

### User documentation and evidence

Update [AdaScript Libraries](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptLibraries.md) with the Project menu's **Project Dependencies** entry, the Files branch, and the recovery flow. Add a Files-view mention with a link from [Studio Guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md). Preserve its existing DocC Topics entry. Refresh and verify the corresponding offline Studio articles through the documentation generator.

Exercise the existing `example.gameplay` library from the guide, browse and open `Sources/Health.ada`, then use a temporary project and a local test fixture to verify a transitive package, restore-needed state, and removal. Run the DocC guide and offline checks. Capture the mounted desktop navigator states for review and record the actual platforms checked.
