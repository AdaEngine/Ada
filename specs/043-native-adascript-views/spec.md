# Feature Specification · Native AdaScript views

**Item** 043-native-adascript-views · Improvement · Draft for approval · 2026-12-17

## User Scenarios & Testing

### User Story 1 · Compose a reusable panel (P1)

A game author writes a container in AdaScript and mixes engine controls, custom Swift views and nested script views. A package author exports a Swift view with `@AdaScriptView`.

**Independent test** Mount the same panel in Preview and Play. Change its title while a child owns focus. Its focus and local state survive. Pass a number as the title and verify an error at the argument before activation.

```swift
struct GamePanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
            Divider()
            content()
        }
    }
}
```

### User Story 2 · Play a battle with a screen HUD (P1)

An author attaches a scripted HUD to a scene. Health and charge track gameplay. Victory and defeat each show a restart button. A player can restart without a page reload.

**Independent test** Change camera pose and viewport, take damage, charge, finish both ways and restart in desktop Play, Studio Web Play and standalone Web Player. Verify the captured HUD stays anchored, never appears in floor reflections and one activation resets the battle once.

### User Story 3 · Build a dynamic inventory (P1)

An author mixes controls, optional content and per-item views in a reusable list. A row can show a different view for each kind of item.

**Independent test** Edit one row, reorder the items, insert a row, remove another and activate the moved row. Verify selection, local state and action target follow the item. Switching the item's branch replaces only its branch subtree.

```swift
GamePanel(title: "Inventory") {
    List {
        Section("Equipment") {
            ForEach(items, id: \.id) { item in
                if item.isWeapon {
                    WeaponCard(item: item)
                } else {
                    ItemCard(item: item)
                }
            }
        }
        Button("Close") { close() }
    }
}
```

### Edge Cases

Empty content produces zero children. Reject duplicate sibling keys, ambiguous imports, unknown builders, wrong callback types and unavailable host extensions with source locations or document paths. A failed reload keeps the last valid tree. Dropped instances and retired generations cannot receive events. Reject recursive expansion and enforce host limits for nested or oversized content.

## Requirements

### Functional Requirements

- **FR-01** Support `struct Name: View`, computed `var body: some View`, typed stored inputs, inferred construction, constrained content and identifiable element parameters, trailing closures and member key paths. No mandatory `@view` annotation. Keep ordinary gameplay syntax compatible.
- **FR-02** Support empty, single and heterogeneous blocks, locals, if/else, keyed ForEach and for-in over identifiable items. Preserve modifier order and repetition. Each builder parameter has its own typed input list, result and label. Support multiple named builders, including header, content and footer.
- **FR-03** A caller retains lexical ownership of captured values and actions. Each placement of content has separate mounted identity. A container can forward content or enumerate logical children through `Group(subviews:)`, decorate and reorder them. Preserve explicit container boundaries.
- **FR-04** Support static, data-driven and mixed List content with sections. Each data item in a row builder or direct List ForEach contributes one keyed row, including multiple sibling views grouped vertically. An empty row body contributes no visible content. Outside a list, ForEach exposes its children in order. Use stable IDs for mutable collections. Reject positional identity for reorderable data.
- **FR-05** Share the same signatures across completion, validation, Preview, Play and export. Support native layouts, text, images, shapes, buttons, bindings, styling and exported Swift composites including builder containers. Diagnose unsupported exports at build time.
- **FR-06** Support local `@State`, `@Binding`, read access to declared ECS components and resources, and typed actions. Queue world mutations for a safe gameplay phase. Consume handled pointer and touch input and prevent focused or modal controls from triggering gameplay commands.
- **FR-07** Preserve existing visual-editor `.ui` assets, bindings and actions. Allow document and script views to compose via their declared inputs and events. Studio Web must validate and retain scene UI and scriptable components. Bundle dependencies, images and fonts with the game. Distinguish project ZIP from a runnable export.

### Key Entities

A view declaration defines reusable content. A builder describes delayed content with typed parameters. A mounted instance owns state at a structural location. An item key identifies data across updates. A host catalog declares available native controls and modifiers.

## Success Criteria

### Measurable Outcomes

- **SC-01** Both examples compile in complete fixtures. A three-slot dialog, a custom row builder and a container decorating repeated identical child types work across Swift and script boundaries. Invalid calls fail before mounting in all hosts.
- **SC-02** The same battle fixture passes Story 2 with scripted and document HUDs, Cyrillic labels, bundled and project fonts, mouse, touch and keyboard. Existing document projects open without conversion.
- **SC-03** In a 10,000-item fixed-height list, initial row construction stays within the visible range plus configured overscan. Reordering preserves surviving mounted rows. Fast scrolling during reload never displays data from a different row or generation. Removed or stale callbacks cause zero gameplay changes.
- **SC-04** Repeated state changes require zero runtime name lookups for linked UI constructors, argument labels, modifiers and action targets. An incompatible player reports the missing capability before launching.

## Assumptions

The scope covers view-specific language features. General Swift compatibility, arbitrary generic specialization, a new visual editor, arbitrary code-to-document round trips and runtime Swift downloads are outside this improvement. Existing game projects and the parallel web-agent work remain untouched during design.

## AdaEngine Design

### Ownership and constraints

AdaScriptCompilerCore parses source-located builder syntax. AdaUIDescription carries versioned signatures and an ordered representation shared with document authoring. AdaEngineMacros supplies Swift export adapters. Native plugins register compiled factories before freezing a per-session catalog. Stable descriptor IDs and versions link to local indices and typed argument positions. Validate the catalog against the target host before activation. Never persist local indices.

AdaScripting evaluates expressions, captures and actions under VM isolation. AdaUI executes the structural program on the main actor using detached values and scoped tokens. Native factories cannot retain VM objects or reenter the VM during layout. Lazy containers request data snapshots for needed rows through the coordinator. Keep structure and keys available without building every row. Reject stale generations and refresh changed captures even for unchanged IDs.

Queue missing visible-row evaluations outside layout. Apply answers only when the generation, item key and input revision still match, then invalidate affected rows.

Share primitive node construction with Swift. Exported composites use normal AdaUI view construction and native content adapters. Preserve environment, focus and state through reconciliation keyed by parent, call site, placement, branch and item identity. Retain independent child instances. AdaScene owns gameplay synchronization. Studio and AdaWebPlayer install scene-scoped script registration before decoding, binding services and post-camera overlays. Preview must isolate gameplay effects.

Follow ADR-0010 and ADR-0016. Record the replacement decision before enabling script UI, once compiler, host, Preview and export acceptance evidence exists. Keep unavailable paths closed until then. No Studio chrome redesign is proposed.

### User documentation and evidence

Publish `Sources/AdaScripting/AdaScripting.docc/NativeGameUI.md` from `AdaScripting.md` Topics and link it from the Studio gameplay recipes. Cover builders, list identity, native exports, host limits, document compatibility and the battle example. Verify example compilation, DocC navigation, native and browser captures, input, reload, row counts and a clean standalone export. Align Studio authoring guidance with verified host capabilities.
