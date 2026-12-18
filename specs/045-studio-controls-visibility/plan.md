# Implementation plan for Ada Studio control visibility

## Approved contract

[Specification](spec.md), revision `5009d1341b39645af197fa3f039d65129b81ff0007f110e2de6e65c54eac34f1`. Implement the native desktop workspace in AdaUI. Keep existing project, run target, authorization, collaboration and session APIs.

## Technical context and ownership

- **Trees and rails.** Keep density in `EditorAppearanceSettings.swift`, using one preset per workspace. Propagate its metrics into `EditorProjectSidebar.swift`, `EditorProjectTreeRows.swift`, `EditorSceneHierarchySidebar.swift`, and `EditorChrome.swift`. Reuse the bundled Material regular and filled-compatible glyphs from the bold resource for folders and generic files. Measure the animated rows and drag targets with the same metrics. Share existing semantic colors.
- **Workspace actions.** Group project, mode and account in `EditorTopToolbar.swift`, `EditorToolbarRegions.swift`, and `EditorAgentWorkspace.swift`. Expose the collaboration panel through the existing command handler and `EditorMenuBar.swift`. Keep the account button avatar-only at rest when authenticated. Route sign-in to `EditorCloudAccount`. Reuse account, AI Credits, Agent and session routes from the mounted workspace.
- **Keyboard and menus.** Carry labels from `UIMenuBuilder.swift` and `MenuBarModifier.swift` into `ContextMenuModifier.swift` and the opt-in Studio style in `ContextMenuPlugin.swift`. Use the same command/binding description for toolbar and rail help. Use exact modifier matching for Studio menu commands. Keep transient edit and voxel controls scoped to their real focus owners; leave macOS native menu sizing to the operating system.
- **Docs.** Amend the compact workspace and toolbar designs. Update the linked Studio guide and hierarchy article, both language catalogs, and regenerate offline docs and bundled recipe copy when required.

## Constitution check

The exact specification was shown and explicitly approved. No dependencies or settings migrations outside the approved UI scope. Use Swift Testing against the owning paths. Run native Windows checks with MSVC 14.44 and the pinned Swift toolchain on D drive scratch; record missing macOS/Linux runtime coverage as blocked. Review in a separate context with the final diff and evidence.

## Verification

Record Red/Green/Refactor for preference, geometry and keyboard semantics. Validate menu presentation metadata, shortcuts in text/terminal/viewport/Play focus, and screenshot the native Windows ViewBuilder example across standard/large, narrow/wide and EN/RU states. Verify the Cloud paths with signed-in/signed-out fixtures or authenticated runtime availability. Run the contribution profile and offline-doc/localization checks.

