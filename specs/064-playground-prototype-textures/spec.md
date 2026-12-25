# Kenney textures and the Playground 3D Starter

**Improvement 064** · Approved with the requested silver-white and black finish · 2026-12-23

[Rendered proposal](preview.png) uses the supplied Light 02 PNG and the starter mannequin. This design study uses a separate renderer to illustrate the inspector, surface scale and material intent. The shipped scene uses AdaEngine. Lighting and reflections will differ.

## User Scenarios & Testing

### 1. Choose a surface in Playground (P1)

Select Ground or another primitive 3D mesh, open Texture in the mesh inspector, choose a color and select a numbered tile. Adjust U and V repeat, then Apply. The scene and Run show the same surface. Cancel or Escape discards the pending change. None removes the texture while preserving the mesh and tint. The picker remains available when editing an older project.

**Independent test.** Select Orange 06, apply it twice to different objects, change one object's repeat, undo, redo, save, reopen and run the exported project offline. Check that the other object is unchanged and that both share one image.

### 2. Explore a new 3D Starter (P1)

Create a 3D project. The floor is a continuous light prototype grid four times the original area. The character's silver-white armor catches the light while the black joints stay matte. Walk past the old boundary, sprint, jump, orbit and cross the new edge to respawn.

**Independent test.** Move from the center to 40 units on either axis and then past 52. Confirm that the player only falls outside the new platform. Check that the grid retains consistent spacing and selection targets the ground itself.

### 3. Pull the camera back (P2)

Inspect the mannequin and the grid from near, medium and overview distances. The shadow should still anchor the player where it used to disappear. Grid lines should fade smoothly into the distance.

**Independent test.** Compare matched editor and Play captures at 6, 22 and 55 units, record the physical frame size at 100% and 150% browser scale, and measure walk and orbit frame times with the same device, viewport and scene.

## Requirements

- **FR-001** Include all 78 supplied PNGs from Kenney Prototype Textures 1.0, with the supplied CC0 notice. Preserve each original image. Group the 13 numbered patterns by Dark, Green, Light, Orange, Purple and Red. Load thumbnails on demand and zoom previews for fine patterns. Keep the full set in the editor library. Copy only applied images and the notice into the project, without duplicating matching content or overwriting user files.
- **FR-002** Use the current WebUI inspector, select and numeric controls. Show the current choice, a visible selection mark, keyboard focus, accessible labels, and English and Russian copy. Support narrow scrolling panels, 44 px touch targets, focus return and a retryable load error. Invalid or nonpositive repeats block Apply. Missing files leave a visible tint and a recoverable warning. Cancel, project changes and stale loads must not modify the scene.
- **FR-003** Applying or removing a texture is one undoable edit. Preserve transforms, tint, metallic, roughness and shadow settings. Repeat in both texture axes, use mip filtering on receding surfaces, and retain the selection in preview, Play, saved projects and exports. Accept only valid project-local resources. Untouched untextured meshes retain their existing appearance.
- **FR-004** New starter ground spans 104 × 104 world units centered at the origin with its upper face at zero. Use Light 02 repeated 13 × 13 for a four-unit major grid. Replace all 26 overlapping marking meshes. Keep the controller's half extent at 52 and preserve jump, reset, camera and movement controls.
- **FR-005** In the starter's project copy of the mannequin, set M_Main metallic to 0.68 and roughness to 0.32. Use silver-white for M_Main and matte black for M_Joints, replacing the colored inserts. Preserve the skeleton, skin and animation clips. Leave the source mannequin and unrelated assets intact.
- **FR-006** Use a 96-unit sun shadow range with three 1024² cascades as the initial quality target. Retain the current physical viewport resolution. Verify near contact, medium and overview readability and profile the additional cost before release. Leave global defaults, existing projects and quest lighting budgets unchanged.

### Scope and engineering boundaries

Web Playground owns selection and the 3D Starter. Existing projects gain access to the picker without automatic migration. This change excludes arbitrary imported model material editing, native Studio UI, public Store publishing and edits to saved user scenes. Keep the supported primitive mesh contract compatible across project validation, web player, preview and export. The current primitive loader accepts color and factors only. A texture reference and repeat must survive decoding and reach the material. Merely adding PNG files to the project would leave the ground flat. Reuse shared project resource validation and PBR sampling. Changing a model's embedded material is limited to the generated starter copy.

### Evidence and constraints

The current starter sets a 16-unit cutoff and one 256² shadow map, equivalent to 6.25 cm per texel. The directional shadow shader returns fully lit beyond the last split. A local Chrome test using the running build's WASM and disposable starter snapshots reproduced lost shadows at 22 and 55 units. The proposed shadow settings restored them. The 1220 × 545 viewport retained a 1220 × 545 backing store at 1×. At native browser scale 1.5×, 1378 × 496 CSS pixels mapped to 2067 × 744 physical pixels. Thin raised lines visibly break up at distance. These observations do not establish the rendering conditions of every user device.

## Success Criteria

- **SC-001** All 78 choices resolve to the intended original image. No duplicate images or absolute machine paths appear in the portable project. Cancel and undo restore the prior scene. Original projects open unchanged.
- **SC-002** A new 3D Starter has one selectable floor, zero separate grid strips, correct grounding at 40 units, respawn beyond 52 and a visibly differentiated suit with all four animations working.
- **SC-003** Matched captures show a shadow at all three test distances, including a comparison with shadows off. Inspect oblique motion for dotted lines and flicker. Report median and p95 frame time against baseline and investigate regressions over 10% before shipping.
- **SC-004** Verify keyboard and pointer selection, disabled and error states, EN/RU at 360 px and desktop widths, and touch emulation. Run browser regression, project round-trip, player, applicable GPU and guide checks.

## User documentation

Update [Ada Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) through its existing AdaEngine Topics entry and the [offline browser guide](../../Editor/Documentation/AgentGuides/browser.md). Include the Orange 06 example, repeat scale, export, the updated starter boundary and the distinction between new and existing scenes. Verify navigation, offline guides and the documented example.
