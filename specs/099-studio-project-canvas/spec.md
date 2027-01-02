# Feature Specification · Studio Project Canvas

**Item** 099-studio-project-canvas · Feature · Draft for approval · 2027-01-01

## User Scenarios & Testing

### User Story 1 · Start with an agent already on this computer (P1)

The first-run assistant shows available local agents and whether each can be used or needs setup. The next step lists image providers and compatible models, including Codex Image when available through the user's existing connection. The following step offers Ada's procedural 3D generator and shows the compatible media integrations that are actually available. The user can skip optional media setup, open their project list, select a project and open a Canvas file alongside their other documents.

**Independent test** Open a fresh Studio profile on Windows and macOS with fixtures for a usable Codex connection, an installed agent that needs sign-in, and no local agents. Check the displayed capabilities and setup actions. Skip optional choices, open a project, and return to provider settings later.

### User Story 2 · Turn a set of references into an image or model (P1)

From **New File**, a creator makes `Lighthouse.canvas` and opens it in its own document tab. On the board, they write “An old lighthouse with a brass lantern”, paste a reference image and a URL, drop a Markdown document, and create a small table of gameplay rules. They select relevant cards and combine them into a Context node. They connect it to an empty Image node, add a prompt below the preview and generate. They can reuse the resulting image and context as inputs for a 3D Model node or a Scene node.

**Independent test** Paste text, an image and a URL. Drop a Markdown document and an existing GLB. Edit a table, create a Context node from a selection, run an image generation with a connected image reference, and inspect the resulting image on the node. Generate a procedural GLB using a capable agent and the Studio generator. Reopen the project and run a downstream node with the saved links.

### User Story 3 · Make or extend a real Ada Studio scene (P1)

The creator connects their lighthouse brief, rules and a generated GLB to an empty Scene node. A scene-capable agent prepares a draft with a camera, lights and a placed lighthouse. The creator previews it, saves it as an `.ascn` file and opens it in the regular scene editor. On an existing scene card the creator can instead add a model through Studio's normal insertion command.

**Independent test** Generate a draft from linked context. Confirm that the preview resolves its model. Save and reopen the scene in the editor and verify the referenced model, camera and light. In a separate existing scene, add the same GLB from the Canvas and undo that placement using normal scene history.

### Edge Cases

- An executable may exist without a working connection. An image or 3D provider may be missing, disabled or signed out. Show an actionable state and keep existing board content available.
- Opening an already open Canvas file focuses its existing tab. An invalid or unsupported Canvas document shows a recovery diagnostic and remains available on disk.
- A provider may accept text and one reference image while a Context node holds several. Identify incompatible inputs and let the user choose a supported subset or another provider before running. A URL is a reference card. Fetching content requires an explicit action through an available tool.
- Reject cycles in generation inputs. If an input file moves or goes missing, update references through supported project rename operations or show a recoverable missing-file state with a relink action.
- Cancelled, failed and superseded jobs keep the previous successful result available. A retry or late completion cannot publish twice or replace a newer result.
- Scene insertion must honor the active document revision and report conflicts with unsaved edits. A pending Scene draft can be discarded. Failed save or insertion must leave existing scene documents intact.

## Requirements

### Functional Requirements

- **FR-001** Reuse desktop agent discovery on first run. Display detected agents, their readiness and the corresponding connection or sign-in action. Discover and list capability separately for chat and each media type. Recheck availability on request. Discovery performs no generation, provider enablement or installation.
- **FR-002** Provide skippable setup for agent, image and model capabilities. Show video and audio capability entries after 3D and only offer configured, supported providers. Reopen setup choices in existing Settings. Preserve existing project-level media permission and provider confirmation when applying setup defaults.
- **FR-003** Create named `.canvas` documents through the project's **New File** flow. Each file appears in the project navigator and opens in its own filename-labeled workbench tab alongside scenes and other files. Support multiple boards per project, with independent document content and normal Save, Save All and close behavior. Persist cards, positions, relationships, prompts and result references in each file across restart. Keep boards usable for writing, organizing and inspecting assets without a connected agent.
- **FR-004** Add Text, Document, Link, Table, Image, 3D Model, Scene and Context nodes. Text documents display scrollable content sourced from the project file. Tables support adding and editing rows, columns and cells. Existing Studio asset types can appear as file-backed cards with their normal preview and open action where supported. The first release requires previews or open actions for scenes, images, GLB/glTF, VOX, and audio supported by Studio. Additional formats can appear as file references.
- **FR-005** Paste clipboard images, plain text, URLs and supported file items into the board. Drop project or external files onto the board. Project assets reuse existing resource references. External files are imported through the owning mechanism or retained as explicit references where applicable. Standard text paste remains available inside a focused editor.
- **FR-006** Combine selected cards into a named Context node that references each member in visible order. Context nodes and direct input links can be reused across multiple destinations. Each job resolves the explicit input set, de-duplicates by identity, and identifies the text and media the selected route can consume. Moving an item on the board does not change inputs. Generating one output leaves downstream runs under user control.
- **FR-007** Image, 3D Model and Scene nodes support an existing file or an empty node with a prompt field and a Generate action. Show the execution route, progress, linked inputs, failure details and result. Keep successful results available for downstream references and open them in the existing editor where applicable.
- **FR-008** Route supported image requests through the configured Studio image service, including its Codex route; route procedural models through agent-authored AdaScript and the existing model generator. Existing external connectors can be listed when the user has configured them and their capability is verified. For the first release, dedicated external text-to-3D providers and new video/voice/music generation integrations are follow-up work. Existing files of these kinds can be referenced. A new service cannot be inferred from an executable name.
- **FR-009** Save successful generated media to normal project assets with unique destinations and validate it through Studio's existing import or resource paths. Create scene-generation results as previewable drafts and provide an explicit **Save scene** action that publishes a valid `.ascn` to the project. Give Scene cards an **Open scene** action after publication. An explicit **Add to Scene** action delegates to normal editor operations and creates an undoable edit where supported. An asset-to-scene use shown by Canvas reflects a real authored resource reference.
- **FR-010** Canvas provides visible selection, keyboard focus, a keyboard alternative to dragging and reachable actions in narrow desktop windows. Use AdaUI controls, existing Studio colors, fonts and Material Symbols, plus English and Russian labels. Show setup, unconfigured capability, empty node, linked node, running, completed and failed states in rendered acceptance.

### Key Entities

- **Canvas document** owns the spatial arrangement, typed cards, links and generation references for one board. A project can contain multiple Canvas documents.
- **Context node** references an ordered collection of input cards, including documents and tables.
- **Generation run** captures the target, prompt, resolved inputs, selected route, state and output references.
- **Project resource** is the existing file or scene addressed through Studio. Preview cards resolve those resources. Usage links reflect authored scene data.
- **Capability** combines provider readiness with the operations and inputs that route actually supports.

## Success Criteria

### Measurable Outcomes

- **SC-001** A usable existing Codex connection can be selected on a fresh desktop profile without reentering credentials. Test both successful use and a detected executable that needs further setup. A creator completing zero optional provider steps can open a project and use Canvas.
- **SC-002** The lighthouse workflow uses at least one pasted image, one document and one edited table. After reopening the project, one reusable Context node feeds at least two destinations. A supported image reference reaches the image service. An incompatible input produces an actionable selection before any request is sent.
- **SC-003** A successful model run produces one validated project GLB, and the scene preview and saved scene resolve that GLB. Repeating the save or insert action during completion does not duplicate it. A model insertion in an existing scene can be undone through normal scene history.
- **SC-004** On both desktop platforms, inspect first run and the board in English and Russian. Exercise keyboard operation, narrow layout, provider unavailable, active generation, completion and failure. Verify through reopens that board arrangement and authoritative scene references survive separately.
- **SC-005** Create two Canvas files in one project and open them alongside a scene. Each tab displays its filename. Edit both boards, save them, and reopen their files from the navigator. Each restores its own nodes and links. Opening either file again focuses the existing document tab.

## Assumptions

- The first release targets native desktop Studio on Windows and macOS. Broader platform support can reuse the project model in a later scope.
- An image provider is required for the selected image workflow and an agent with the relevant authoring tools is required for local model or scene generation. The Ada model generator makes procedural assets suited to authored shapes such as the lighthouse. Organic character generation is follow-up scope.
- Video and audio setup belongs in the overall journey after the initial agent/image/model setup. New external media integrations are deferred while existing media and provider settings remain available.
- Scene generation publishes on **Save scene**. This proposed commit point keeps a draft inspectable before it becomes a project file. Existing scene edits require an explicit insertion action.

## AdaEngine Design

### Visual proposal

[Canvas file open beside a scene and a second board](canvas-proposal.png)

First run reuses Studio's compact settings hierarchy. Add Canvas to the workbench's New File choices and use the standard filename tabs for open boards. Within the selected tab, make the native node board the primary surface. Use a low-contrast dot grid as a subtle spatial guide. Give image, model and scene previews space proportional to their content. Use a smaller treatment for notes and context, with names and resource identifiers next to each preview. Place the selected output's inputs, prompt and actions directly below its preview. Keep add and zoom controls at the edges of the board.

The [public OhMyGame Canvas demonstration](https://www.ohmygame.ai/#imagine) informs content-first sizing and the use of free space between linked elements. The [OhMyGame node implementation](https://github.com/WhiteTowerAI/ohmygame/blob/main/apps/web/src/pages/canvas-nodes.tsx) shows how inputs and generation settings follow node selection. Studio's Shader Graph informs selection, wires and navigation. The mockup uses the Studio theme and Open Sans with original illustrative preview art. It shows a scene draft with linked inputs and a Save action. Production acceptance also covers the other states in FR-010.

### Ownership and alternatives

Reuse the native catalog discovery and established provider and credential settings. Use the existing image service for requests, the AdaScript builder for procedural models, and validated authoring and scene document operations for scenes. Project resource import, preview and revision handling remain owned by the corresponding Studio subsystem. The workbench owns document creation, file identity, tabs and save commands. Each Canvas file is a versioned editor document with project-relative resource references. Scene documents and assets remain the authoritative files. Store usage as derived links, so Canvas and the scene editor reflect the same authored data.

The first-release model route uses the procedural builder because it already emits project-ready GLB files. External model providers can later expose capabilities through the same selection surface. Explicit Context links make the inputs inspectable and reproducible. Automatic use of every nearby card and automatic regeneration would make scope and external requests unpredictable.

### User documentation and evidence

Write `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioProjectCanvas.md` for desktop Studio creators. Add `<doc:StudioProjectCanvas>` to the detailed Studio topics in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and register the article for offline help in `Documentation/DocCTheme/guides.json` through the existing documentation workflow. Cover first run, reconfiguration, creating and reopening Canvas files, working with multiple tabs, supported formats and routes, clipboard and document references, Context links, cancellation, saving a scene and inserting a model. Verify the lighthouse workflow against production entry points on Windows and macOS, with a working provider fixture for repeatable tests and a live Codex generation check where the configured environment permits. Build DocC, run the guide and offline catalog checks, and include the visual and example evidence in review.
