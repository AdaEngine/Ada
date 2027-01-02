# Feature Specification: Canvas Card Interactions

**Feature Branch**: `104-canvas-card-interactions`

**Created**: 2027-01-02

**Status**: Draft

## User Scenarios & Testing

### User Story 1 - Work directly from a media card (Priority: P1)

A creator adds a 3D Model card, picks an existing file or connects a description and image, then starts generation from the selected card. The resulting mesh appears in the card with an orbitable preview. The same selection pattern applies to Image, Audio, Video, and Scene.

**Independent Test**: Add an empty model, connect text and PNG, select the empty card, submit through the panel, and verify that the generated GLB appears in the same card. Repeat with an imported model. Deselect the card and verify the preview and links remain in place. Generate a scene, preview the draft, and open the published scene.

### User Story 2 - Organize and edit text on the board (Priority: P1)

A creator opens a board with older Note cards and adds a Text card. They resize a Text card from its corner, apply a tint to identify related cards, and save the board.

**Independent Test**: Open a version 1 Note board and a version 3 linked board. Existing text and links remain editable. Add Text, resize and tint it, reopen, and check its size, tint and connections. Repeat the resize at a different board zoom. Verify that media stays legible when tinted.

### Edge Cases

- A missing result or unavailable renderer leaves the card visible with an actionable diagnostic and its existing open action.
- A generation provider may be missing, disabled, or accept a narrower set of references or settings. The selected card keeps its references and prompt and shows why it cannot submit.
- Links may be dragged while a panel is closed. Card edges and link endpoints remain stable while a card is selected, resized or moved.
- Closing a board cancels generation and releases preview resources. Failed generation leaves any previously working asset usable.
- Narrow windows and low zoom preserve access to essential controls and the keyboard alternative to dragging.

## Requirements

### Functional Requirements

- **FR-001** Expose one Text action in the add menu. Render older Note cards as Text and preserve their identity, contents, links and save behavior.
- **FR-002** Anchor valid connectors at the vertical center of the preview or content body, on its left or right edge according to direction. Exclude its title and generation panel from the anchor calculation. Use the same geometry for display, picking and drag preview. Expose compatible directions.
- **FR-003** Expose one add action for each of Image, Video, Audio, 3D Model, and Scene. Each type may be created empty or added from a project file. Integrate with the current asset picker and import paths. Retain the output destination and referenced assets when loading v3 generation cards.
- **FR-004** Show the selected media or Scene card's generation panel directly below its preview. Show linked references, editable prompt, the configured model or provider, settings supported by the selected route, and a submit action. Hide this panel on deselection while retaining the card preview and prompt. Surface progress, cancellation, failure, latest output and old output where applicable. Keep the existing explicit Scene preview and save flow.
- **FR-005** Use the existing configured image service for Image and the current Codex and procedural model routes for 3D Model and Scene. Show the panel for Video and Audio and list verified configured generation routes when available. If no compatible route is available, show its status and disable submission. Keep importing and previewing existing media available. Adding a dedicated video, voice or music provider is outside this improvement.
- **FR-006** Preview imported and generated 3D models inline through Studio's native model preview. Allow orbit in the selected preview while preserving board gestures outside it. Use a settled preview for inactive cards and bound live rendering to visible selected cards. Retain the original Open action.
- **FR-007** Resize the Text card's body from a visible corner handle when selected. The gesture changes the card rectangle in board coordinates. Keep text readable and editable with natural wrapping. Preserve the size on save and reopen and apply finite bounds on load. Provide a keyboard-accessible size control.
- **FR-008** Let the creator set or clear a tint from a small palette using Studio theme accents. Apply it to the title and frame and, where readable, to the text card surface. Leave image/video/model pixels unchanged. Retain an independent selection cue and persist the tint per card.

### Key Entities

- **Canvas card** stores spatial geometry, tint, asset identity, references and generation draft or result. Older cards decode with standard size and automatic tint.
- **Selection** determines the active editing controls, model viewport ownership and generation panel.
- **Generation route** owns the supported model, settings, accepted inputs, job state and artifact validation.

## Success Criteria

- **SC-001** A single Text action and a single add action per media type appear in the menu. A saved legacy board retains the same text and input identities when reopened.
- **SC-002** In a mounted board, two references can be attached at the displayed center socket before and after text resize, selection changes, pan and zoom.
- **SC-003** A configured model or scene generation completes through the selected card. The model reaches the native viewport, and a published scene opens with its imported model, camera and light.
- **SC-004** A card with no available provider explains its state and sends no request. Successful and failed submissions preserve their references. An unavailable preview retains its asset identity.
- **SC-005** Render compact and wide desktop workbenches in English and Russian. Exercise empty, selected, focused, missing-provider and loaded-model states. Record the observed platforms and states.

## AdaEngine Design

### Visual proposal

[Canvas with a tinted Text card, center connectors and a selected 3D preview](canvas-card-proposal.png)
[Selected Text card with tint options and resize handles](canvas-text-proposal.png)

The user's Canvas captures inform the placement of the preview, sockets and generation panel. Studio's existing theme, Open Sans and Material Symbols define the controls. The 3D card uses the same preview content before and after selection. The tinted Text card uses standard text size, an accent swatch and a corner resize handle.

### Ownership and compatibility

The Canvas document owns persistent card data and compatibility. The Canvas view owns selection, panels and card actions. Reuse shared node geometry while keeping other graph editors' socket behavior. Use the existing native model viewport and asset loading path, Studio image generation settings and credential routing, and the current procedural model/scene generation owner. Keep older formats readable and promote serialization only when new data requires it.

New provider integration, bulk recoloring, rescaling the entire board from a text card, and additional media formats are outside this improvement. The change applies to native Windows and macOS Studio. The [approved Project Canvas design](../099-studio-project-canvas/spec.md) remains the contract for board and asset lifecycle behavior.

### User documentation and evidence

Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioProjectCanvas.md` through the existing Studio topic and offline catalog. Walk through opening an older board, attaching and generating a model, selecting each media type, and saving sizing and tint. Verify examples with a provider fixture and preview tests. Run DocC and the offline guide check and record rendered Studio evidence.
