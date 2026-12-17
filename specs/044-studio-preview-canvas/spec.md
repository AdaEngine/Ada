# Feature Specification · Studio preview canvas

**Item** 044-studio-preview-canvas · Improvement · Draft for approval · 2026-12-17

## User Scenarios & Testing

### User Story 1 · Test a HUD without starting Play (P1)

Open Game.ada. Static mode shows the saved inputs and a rendered view. Start Interactive and test the actual HUD. Damage shows defeat. Restart restores the starting values. Charge shows victory. A second restart works.

**Independent test** Run the battle fixture with pointer and keyboard. Verify local state, bindings, script actions and a nested document at different scales. Compare scene files and the live Play world before and after the exercise. Neither changes.

### User Story 2 · Check different displays (P1)

Switch between a desktop, wide screen, tablet, phone and a custom size. Rotate the phone, resize the panel and inspect the same battle state. The logical size drives layout. Zoom only changes the display transform.

**Independent test** Check 1280 × 720, 1920 × 810, 1024 × 768 and 390 × 844 plus their rotations. Verify the four corners, safe-area guides, center, scrolling and an off-center control at Fit, 50%, 100% and 200%.

### User Story 3 · Work on another monitor (P1)

Drag the split, temporarily expand the canvas across the workspace, or move it to a resizable window. Continue editing the same file. Close the window to dock it back with the previous split and session intact.

**Independent test** Detach during a victory, edit a label, introduce a broken change, correct it and dock. Keep the last working frame on failure. Verify one action per click, correct focus and one active input owner.

### Edge Cases

Cover unsaved buffers, missing inputs, unsupported actions, narrow windows, high DPI, mixed DPI monitors, multiple workspaces, switching documents with an active pointer, losing focus mid-gesture and project closure while detached. A failed interactive initialization must offer a reason and a route back to Static.

## Requirements

### Functional Requirements

- **FR-01** Default to Static. Explicit Interactive creates a disposable, isolated preview session for the selected view and its declared model. Run local state and bindings and resolve mapped UI actions in the sandbox. Never silently substitute no-op handlers in Interactive. Deny external effects, privileged host calls, live-world writes and persistent writes. If a capability cannot be safely provided, report it and offer Play separately.
- **FR-02** Share the existing native canvas between AdaScript and other supported previews. Route pointer, wheel, keyboard, text and touch through one inverse transform with clipping and focus ownership. Cancel in-flight gestures on ownership changes. Keep the workbench shortcuts available outside the canvas.
- **FR-03** Provide device presets, editable logical dimensions, rotation, Fit, actual size, zoom steps and pan. Phone framing and safe-area guides stay outside the authored UI. Preset changes lay out the existing state again. At narrow widths wrap or collapse secondary controls while keeping every action reachable.
- **FR-04** Support a draggable split, reversible full-workspace expansion, detach and dock. Preserve the last split, device and zoom per document. Move one session between hosts. Do not copy the running world or run duplicate actions. A detached window remains bound to its source document. Reattach on window close. Dispose on project closure.
- **FR-05** Distinguish source refresh from state reset. Retain compatible state through valid edits. Keep the previous frame with an accessible diagnostic on errors. Report an incompatible state reset. Preserve the existing isolated Static path, including legacy document previews.
- **FR-06** Use existing editor theme roles, fonts, Material Symbols, tooltips, real button and dropdown semantics, visible focus, white text carets and English/Russian labels. Cover hover, pressed, persistent selection, disabled, loading, empty and error states.

### Key Entities

A preview session owns one document identity, model generation and state. A presentation stores docking, device size, scale and pan. A viewport transform maps between logical and window coordinates.

## Success Criteria

### Measurable Outcomes

- **SC-01** Static cannot mutate gameplay. Interactive completes both outcomes and two resets without launching Play or modifying project files. Each activation fires exactly once.
- **SC-02** Device changes, rotation and docking retain the selected state. All tested controls hit within one logical pixel of their visual positions.
- **SC-03** At 320 logical pixels panel width all commands remain reachable. A large window can allocate its entire central area to the preview and restore the old split. Closing a detached window never leaves a hidden running instance.
- **SC-04** Inspect rendered Windows and macOS results in English and Russian. Exercise keyboard navigation, focus, errors, high DPI and the transition between embedded and detached hosts.

## Assumptions

Desktop Ada Studio is the target. Preserve browser and mobile behavior. The device frame simulates logical size and safe areas. OS emulation and a full game simulation are outside scope. The sample HUD in the design is illustrative. No project conversion or game art changes are required.

## AdaEngine Design

### Visual proposal

Use Xcode Canvas as the interaction reference and the existing Studio workbench as the visual reference. Put compact commands and size controls above the viewport so the toolbar cannot obscure game controls. Show the execution state and logical size below. Retain a visible resizable divider. The second row wraps on narrow panels.

[Interactive layout study](preview.html) · [Embedded](embedded.png) · [Detached phone](phone.png) · [Narrow panel with wide device](narrow.png)

The HTML study illustrates layout, resizing, zoom and sample actions. It uses bundled Studio fonts. Its separate window is a visual example. The production implementation uses AdaUI and transfers a single native session. No web view or mock gameplay handlers ship.

### Ownership and constraints

EditorCenterWorkbench owns docking and document selection. EditorPreviewViewport and EditorPreviewHostView share controls and the display transform. A main-actor coordinator manages window lifecycle. AdaScriptPreviewSnapshot remains the read-only Static input. An opt-in sandbox uses declared dependencies and isolated script instances for Interactive, with bounded execution, explicit capabilities, detachable callbacks and cancellation. If a model depends on an unavailable system, surface that limitation. Avoid a hidden full Play session because it could execute unrelated startup logic.

### User documentation and evidence

Update the native game UI article in Sources/AdaScripting/AdaScripting.docc/NativeGameUI.md and the Studio gameplay recipes, preserving DocC navigation. Document the two modes, supported actions, standalone window, reset, keyboard controls and non-emulated device behavior. Validate the example, offline documentation catalog, editor tests, render captures and independent review before release.

