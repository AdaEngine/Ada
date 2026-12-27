# Feature Specification — Component cards in the scene inspector

- **Work item** `076-component-inspector-cards`
- **Branch** `codex/component-inspector-cards`
- **Status** Draft for design approval

## User Scenarios & Testing

### Scan and edit any visible component (P1)

1. Select an entity with Transform, UI Component, and additional built-in components. Each visible component in the native scene Inspector has a distinct bordered card, a labeled header, and the same disclosure placement. Open, close, and edit each card in place.
2. Select a custom or reflected component. It uses the same card with a legible header and its existing property editors, including any nested groups. A component that can be removed shows its existing remove action with a localized hint. Required components remain visible and editable.

### Recognize categories at a glance (P2)

1. Compare components from Core, UI, Rendering, and Physics. Their headers use stable low-opacity tints from Studio’s existing theme. Readable names and the disclosure affordance convey identity and state independently of color.
2. Collapse a card, change selection, and return. Category tint stays consistent. Hover, focus, selected, and pressed feedback remain visible. At narrow width, a long Russian label can wrap while the removal action stays reachable.

## Requirements

- **FR-001** Reuse the approved UI Component card shell for visible entity components in the native desktop scene Inspector. Share header appearance and state semantics while preserving component-specific editors and actions.
- **FR-002** Resolve a stable header tint from the existing component category using Studio colors. Use a neutral header when no category can be resolved. Keep destructive styling for destructive actions.
- **FR-003** Preserve field editing, existing undo and collapse behavior, localization, and keyboard navigation. Provide localized help and accessible names for icon-only actions.
- **FR-004** Render collapsed, expanded, hover, pressed, focused, and narrow layouts using the existing Studio controls and font assets. Use normal and narrow Windows screenshots for visual verification.

## Success Criteria

- **SC-001** On Windows, one entity renders at least four differently categorized component headers with a common structure. Expand and collapse each and edit an existing Transform field.
- **SC-002** A custom or reflected component uses the same card and a meaningful fallback. A narrow inspector with Russian labels preserves the title, disclosure and eligible remove action.
- **SC-003** Keyboard and pointer tests exercise collapse, focus, and component removal on a disposable project. Record the observed results, localization checks and screenshots.

## AdaEngine Design

The shared card lives in AdaEditor’s native scene inspector. The component registry supplies stable categories and the current component editor supplies the contents. Use a restrained category tint on the header with ordinary theme text and an optional existing Material symbol where its meaning is clear. Category color is automatic. This design follows the compact UI Component proposal already approved for work item 073.

**Visual proposal** [Native component cards](proposal.png). The example uses Transform and UI Component expanded, with Camera and Physics Body collapsed. The exact components in a real panel depend on the scene selection.

### User documentation

Update the existing [Inspector groups and scene hierarchy](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioInspectorGroups.md) guide and refresh the offline catalog. Use the existing DocC navigation. Verify that the walkthrough covers opening a card, editing a property, and seeing the same grouping at narrow widths.
