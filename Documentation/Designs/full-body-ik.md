# Full Body IK and the 3D Rig Graph

Status **Proposed**. Date 2026-11-30.

The contributor approved the desktop visual proposal. This document specifies the
feature contract for separate approval before implementation planning.

[Approved Ada Studio mockup](assets/studio-full-body-ik.png) ·
[Native Animation IK](animation-ik.md) · [Animation Authoring](animation-authoring.md)

## User outcome and first release

Open a skinned 3D character, create a rig, then add named handles for its hands,
feet, and head. Pin both feet and drag one hand upward. The elbow, shoulder,
and torso adjust together while the feet stay within their contact tolerance.
The creator can key the hand, scrub or play the clip, save the rig and clip, and
reopen them to recover the same pose at the same time.

The first release ships one full-body solve per rig, a focused typed Rig Graph,
viewport handles, per-bone settings, control keyframes, and desktop authoring on
Windows and macOS. A rig can also drive a compatible model during Play and in a
game, including from scene markers. Any compatible branched skeletal hierarchy
can be authored by hand. The example uses a humanoid with connected leg chains.

Retargeting, automatic rig creation, terrain queries, physics and balance,
bone creation and weight painting, inverse baking from bones to controls,
user-defined graph execution, and browser and mobile authoring are outside the
first-release scope. Pinned feet constrain pose targets, irrespective of load
distribution or ground geometry.

## Rig asset and graph

- A new bounded, versioned `.rig3d` resource holds an asset ID, the complete
  existing `AnimationRigBinding`, named controls, graph nodes and wires, and
  solver settings. Stable IDs identify nodes, controls, and bones. Display names
  are editable. Resource identity, bone bindings, and animation keys survive a
  file rename or display-name change. Reimport with incompatible bone IDs or
  hierarchy requires explicit reassignment. Failed loads preserve the live model.
- `Base Pose` outputs a pose. `Rig Controls` outputs an ordered typed set of
  effector inputs. `Full Body IK` takes both and outputs one pose to
  `Character Pose`. The direct base-pose connection is a valid bypass. The
  same graph state drives Studio preview and runtime. Node positions are editor
  metadata and the node canvas follows the existing Ada Studio theme.
- The default graph opens wired, as shown in the mockup. The user may move
  nodes, disconnect and reconnect typed ports, or bypass the solver. Version 1
  exposes one node of each built-in kind and one incoming wire per input. The
  executable graph requires compatible ports, a reachable output, complete inputs,
  and acyclicity. Invalid drafts show errors beside the affected node or input.
  Preview retains the last valid program while the user repairs a draft. Save and
  scene binding require a valid program.
- Each control has a stable ID, name, handle shape, and default rigid transform.
  A control becomes an effector by binding it to a bone and an optional rigid
  offset from that bone. The offset locates a contact such as a sole. The
  target transform refers to the contact, including its orientation. Position
  and rotation weights each range from 0 to 1, with defaults of 1 and 0. A zero
  weight disables the corresponding goal channel. A pin promotes the enabled
  channels to the higher-priority solve group. Multiple goals may share
  ancestors. Each driven bone has at most one effector in version 1.
- The solver root is an explicit bone. Every effector must be that bone or a
  descendant through the supported hierarchy. The root mode is `Movable` or
  `Fixed to Input`. A movable root may translate and rotate. Only the root may
  translate. Local scale and non-root joint offsets come from the input pose.
- Per-bone settings include rotation stiffness, preferred bend, and limits
  in the bone's rest-local frame. Stiffness of 0 gives free motion, 1 freezes
  the input rotation, and intermediate stiffness resists motion away from it.
  Limits and preferred bend use a documented fixed local axis order. A limited
  axis clamps to its minimum and maximum, a locked axis holds its configured
  angle, and a free axis follows the solve. Validation rejects contradictory
  fixed settings and invalid ranges. An excluded bone keeps its input local
  transform and passes ancestral movement through to its descendants. Excluding
  the root or a driven bone is invalid.
- Keep `.animmod` version 1 and existing animation graphs compatible. The new
  resource lets either feature be authored and versioned independently. A model
  with both runs its existing ordered pose modifiers before the Rig Graph.
  Existing scenes without a Rig Graph follow their current evaluation path.

## Full-body solver contract

Compile the union of paths from each effector to the root. Solve all active
effectors against one joint state so a correction at a shared joint affects each
relevant branch. Independent limb passes would let later limbs undo earlier
contacts. Dense per-frame storage scales with active channels and joints. Keep
compiled topology and scratch buffers on each player, with no global mutable
solver state or frame-to-frame warm start.

Use a bounded, damped least-squares solve over root translation and available
joint rotations. Forward kinematics supplies position and shortest-arc rotation
residuals. Apply limits during trial steps, cap step sizes, and use damping and
bounded backtracking for singular configurations. Bias toward the input pose and
authored preferred bends to resolve redundant joint motion. The first priority
group minimizes pinned residuals. Subsequent steps reduce ordinary goal error
and pose deviation while keeping achieved pins within tolerance. If the pins
cannot all reach tolerance, retain the best finite pinned solution first and
report the residual for each unmet goal. Regularization and stable compiled order
make seek, pause, and repeated samples deterministic for the same input.

Position and rotation convergence are measured from the published contact
transforms. The default positional tolerance is `max(1e-5, 0.002 × rig scale)`
in model units, where rig scale is the greatest rest path length from the root
to an active effector. The default angular tolerance is one degree. The
inspector can change either tolerance and iteration count. Start with 20
iterations and permit 1–64. Early exit checks enabled channels separately.
Bound resource size to 1 MiB, controls to 64, active effectors to 16, and active
solved joints to 128. Compilation also rejects combinations whose worst-case
work exceeds the measured budget established by the implementation plan.

Rigid transforms and positive uniform scale are supported along participating
paths. Reject unsupported rest transforms at binding. If an animated transform
becomes unsupported, retain the current input pose for that evaluation and
report the offending bone. Invalid, missing, or disabled goals affect only the
associated channel or effector. With no valid active goals, the graph passes the
input pose through. An unreachable goal or exhausted iteration budget publishes
the best finite constrained result with per-goal diagnostics. A nonfinite
result falls back to the current input pose and never reuses an older pose.

## Animation, pins, and publication

`SkeletalAnimationPlayer` evaluates the Rig Graph during finalization, after
clip or Animation Graph mixing, LOD base-pose presentation, and the ordered
modifier stack. The player publishes a single final pose to both scene nodes
and skin palettes. Control edits and scene marker changes re-evaluate this stage
while paused, using the same input pose without advancing clip clocks or events.

Controls use model-space defaults. The animator may set a position or rotation
key in the existing clip timeline. Rig control tracks belong to the authored
`.animlib` clip and reference its rig asset ID and stable control ID. Store them
as typed clip channels in version 3 and retain existing version 1/2 read and
write behavior for their existing data. New control channels reuse the existing
key identity and time-editing machinery and support step and linear position
sampling and step and shortest-arc quaternion sampling. Keys on a deleted
control are reported as incompatible until explicitly reassigned or removed.

Direct clip playback, preview, loop, and seek use the authored clip's logical
time. The base Animation Graph samples controls from its clip leaves at their
logical times. A blend uses the same normalized input weights as the skeletal
blend and resolves mask weights using the driven bone. An unkeyed channel falls
back to its control default. Additive nodes carry control values from their base
input. An authored control track on an additive overlay gets an actionable
diagnostic, since that overlay does not supply control values. Crossfades blend
control position and orientation alongside the corresponding base poses.

An enabled scene marker override supplies the final control target in Play.
Resolve all marker transforms from the same current-scene snapshot and convert
them to model space before solving. Marker references are stable scene IDs and
remain instance-local, with the same scope and animated-subtree restrictions as
existing IK bindings. A missing marker disables that effector for the current
evaluation and displays its identifier. A pinned control fixes a contact in its
target's space. Model-space pins support in-place posing. A static external
scene marker holds the contact in world space as the character owner moves.

## Studio and integration

The existing viewport shows shaped handles grouped by body, right side, and left
side, with an obvious active transform gizmo. Selecting a handle also selects
its row in the Controls panel and timeline. Handles have text or shape cues in
addition to color. The inspector exposes model-space numeric editing, solver root
and mode, bindings, pin state, bone limits and preferred bend, excluded bones,
and solver settings and diagnostics. Keyboard editing offers the same position
and rotation changes as the viewport. The existing node canvas and animator
dock supply pan, zoom, graph inputs, and timeline transport.

A handle drag previews transient inputs. Release commits one undoable edit.
Escape restores the prior pose. With Auto Key on, releasing the handle edits
the corresponding clip key in one transaction. With Auto Key off, a drag in
timeline mode keeps an unkeyed pose until the user keys or reverts it. Editing
handle defaults is an explicit rig edit. A scene-marker override displays its
source, and viewport editing the overridden channel requires clearing the
override or editing the marker. Save the rig and clip explicitly through their
revisioned documents. Scene binding validates both resources and the scene
revision before replacing the active references.

Reuse Studio's AdaUI theme, Material Symbols, focus and dark-input styles, and
English and Russian localization. The attached proposal establishes the desktop
layout. Production evidence covers active and idle handles, open dropdowns and
errors, keyboard focus, narrow and normal window sizes, and increased text scale.

| Owner | Responsibility |
| --- | --- |
| `AdaAnimation` | Rig DTOs, graph validation and compilation, control-track sampling, bounded solver, and pose finalization |
| `AdaAssets` | Rig resource registration and bounded codecs |
| `AdaScene` | Saved-model binding, per-instance marker overrides and transforms, final scene publication |
| `AdaEditor` | Shared node canvas, controls and gizmos, inspector, timeline, document history, and diagnostics |
| `AdaScripting` and editor authoring service | Existing bounded job and permission model for tool and agent authoring |

The shared authoring service exposes the same inspect, apply, sample, save,
preview, and bind operations to Studio, agents, and API 2 Tools. Existing
project path validation, permissions, request bounds, and revision checks apply.
Game code can update a control on one playback instance without editing the
shared rig or clip. The shared runtime uses platform-neutral Swift. Native
desktop authoring is the first release surface. Validate runtime execution on
Windows and macOS and compile it through the supported shared runtime CI targets.

## Acceptance and documentation

1. A real skinned fixture with connected hip–knee–ankle and shoulder–elbow–wrist
   branches shows a measurable torso and shoulder change when the hand target
   moves beyond arm-only reach. With both feet pinned, their enabled position
   and rotation errors remain within the configured tolerances. Verify joint
   offsets, scales, limits, and excluded local transforms throughout the pose.
   Garden Robot remains the visual reference. Its feet and knees branch separately,
   so it cannot prove shared leg solving.
2. Reachable, overconstrained, singular, opposite-rotation, locked-root, and
   bone-limit cases produce finite repeatable results and actionable residuals.
   Competing goals respect pinned priority, and unsupported transforms, missing
   markers, and incompatible resources follow their declared fallback. Reordered
   control labels and saved updates preserve stable references.
3. On the production path, verify paused edits, direct clips, base graph blends,
   crossfade, LOD, scene markers on independent instances, and coexistence with
   legacy `.animmod`. Compare final node transforms, skin palette, and visible
   deformation. Record warmed solver timings at 1 and 16 active rigs for a
   representative five-effector fixture and exercise the compile-time work cap.
4. In installed Studio on Windows and macOS, create and wire the rig, pose a
   hand with two pins, key it at two times, scrub, undo, redo, save, and reopen.
   Verify that a wrong port, broken wire, or incompatible asset produces an
   actionable error without breaking the last valid preview. Compare the
   rendered viewport and graph with the approved proposal. Exercise the same
   bind and sample operation through the agent and API 2 Tool paths.

Ship `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/FullBodyIK.md` for
Studio creators and Swift developers. Link it from `AdaEngine.md` Topics and the
existing `AnimationIK.md` article, and update the Studio animation authoring
guide. The example adds the hand and foot goals, pins the feet, and keys a
reach. Run it in the production Studio and playback paths, build any included
Swift snippet, build DocC, and regenerate and check the Studio offline catalog.

[Epic's Full Body IK documentation](https://dev.epicgames.com/documentation/unreal-engine/control-rig-full-body-ik-in-unreal-engine)
informs the interaction model. [Buss and Kim's inverse kinematics research](https://mathweb.ucsd.edu/~sbuss/ResearchWeb/ikmethods/)
describes the numerical approach. The proposed solver and Studio interface are
native AdaEngine implementations.

## Starter humanoid in Ada Studio

The scene entity picker gains two templates in its existing 3D group. **3D
Character** places the yellow Quaternius mannequin with its deforming skeleton
and materials. **Humanoid Rig** places the same model and binds a new editable
Full Body IK graph. The selected model or open rig remains the source when a
creator uses **Create Rig** from an imported asset. Saved scenes, existing rigs,
and their model references keep their current bindings.

![Starter humanoid creation choices and a render of the source model](assets/studio-starter-humanoid.png)

The existing picker supplies search, placement under the chosen parent, and
selection of the new entity. Add English and Russian labels using the shared
template row and Material Symbols. Use the existing animation workspace to open
the new rig with the Rig Graph visible. Both templates show the same rest pose
and place the feet at the authored origin within scene-scale tolerance.

The source is the `Mannequin` mesh in `Unreal-Godot/UAL1_Standard.glb` from
[Quaternius Universal Animation Library](https://quaternius.itch.io/universal-animation-library),
licensed CC0 1.0. Bundle a standalone GLB with both materials, the complete
65-joint skin, and inverse binds. Omit the pack's 43 animation clips from the
starter resource. Preserve the source bone names, scale and orientation. Keep
the author, license, source checksum, and derivation with the bundled resource.
The installed Studio resource supplies the model to each project.

Use the existing model import, portable project asset references, and
animation authoring service. Copy the model into the configured project asset
root on first use and share that copy where its contents match. Use an unused
name on a collision with different bytes. For **Humanoid Rig**, derive the
binding from the imported skeleton and save an independent `.rig3d` for
each creation. Seed a pelvis solver root and both hand and foot goals at their
rest transforms. The graph starts connected through Full Body IK with both
feet pinned. The model preview reads the file named in the new rig's binding.
This keeps dependencies portable in Edit, Play, and native export.

Prepare and validate the model and rig before publishing the scene edit. On
failure, report the cause in the existing editor error surface and leave the
scene intact. Repeated creation must never overwrite a creator's asset or
reuse another entity's editable rig. Undo and redo operate on the placement
and binding as one scene edit. Project assets remain available for reuse and
redo under the existing import policy.

Verify both commands in a real temporary project with a custom asset root.
Check repeated creation, name collisions, missing or invalid bundled resources,
parent and selection, undo and redo, and saving and reopening. In the native
Studio viewport, compare the mannequin to the proposal, move a hand, check both
feet and the skinned mesh, then verify the saved binding in Play and native
export. Exercise English and Russian picker rows with keyboard and pointer in
normal and narrow windows. Validate any mobile surface that presents the same
picker with its supported touch sizing. Report each platform actually exercised.
Use the new template to rebuild the Full Body IK demonstration with the
mannequin where the existing demonstration used the block figure.

Update the Full Body IK article and the Animation Authoring guide with the
two creation paths and a hand-reach example. Keep the existing DocC Topics
and Studio guide navigation so creators can find the workflows. Verify the
example while running Studio, build DocC, and regenerate and check the offline
documentation catalog.

### Proposed agent command for the starter humanoid

Add `editor.scene.add_humanoid_rig` to the native desktop Studio agent tool
catalog. A creator can ask the agent to add the ready-to-pose mannequin to an
open scene in one creation call. The same template pipeline serves this call
and **3D → Humanoid Rig**, including the pelvis solver root, four model-space
controls, pinned feet, and an independent saved graph for each mannequin.

The call takes the current `expectedRevision` from `editor.scene.get`, an
optional project-relative `path` to an open scene, and an optional `parentID`
in that scene. Without a path, use the active scene. Without a parent, place
the entity at the scene root. Return the scene path and resulting revision,
the new entity ID, and the project-relative paths of the model and saved rig.
The agent can use these values to pose the character or continue scene edits.
Placement enters ordinary scene history as one edit. The scene follows its
ordinary save behavior and stays open for subsequent edits.

The native scene tool owns argument validation, permissions, and result
formatting. The existing starter-humanoid service owns the asset preparation
and binding. Validate the project, writable scene, revision, and parent before
awaiting the model load, and recheck them before publishing assets and committing
the edit. Preserve the existing authoring permission path. A stale revision,
invalid parent, or failed resource preparation returns an error and creates
no scene entity. Repeated calls with current revisions share the imported
mannequin and each get a different rig. Undo and redo retain project assets
under the existing import policy. The tool uses the shipped model and requires
no download. Publish it on native desktop hosts that expose scene editing and
Full Body IK authoring.

The existing `rigCreate` operation remains available for preparing a graph from
an independently chosen model. The purpose-built scene operation lets the agent
place the packaged template and get the linked graph without reconstructing the
template or depending on UI coordinates. No new pane or picker control is needed.

Test the actual tool in a disposable project with a custom asset root. Verify
two calls with fresh revisions, stale revisions before and during preparation,
invalid parents, a model-name collision, one-step undo and redo, and saved
scene reopening. Check that the returned graph resolves and its hands and pinned
feet can be inspected with `rigInspect`. Exercise the tool from a running native
desktop Studio and verify the character in Play. Report the hosts exercised.

Update the bundled `ada-3d-animation` skill and the existing Full Body IK and
Animation Authoring guides. Keep their current DocC and Studio navigation.
Show a chat request and the corresponding tool call in the guides. Run that
example, build DocC, and regenerate and check the offline catalog.

## Rig workspace layout and navigation

The open rig tab identifies the document. Remove the repeated filename and the
outer workbench padding so the sidebar and viewport meet the document edges.
Keep local padding around labels, controls, and text inputs. Preserve the
Animator boundary and the existing model width resize.

![Rig workspace proposal showing the panel divider, model filters, and move gizmo](assets/studio-rig-workspace.png)

The left sidebar has two independently scrollable panels, **Controls** and
**Model**, when a rig is open. Separate them with Studio's resize handle,
including its visible line, grip, hover state and resize cursor. Drag the
divider vertically to give either panel more room. Keep both headers
reachable in compact layouts and let the lists scroll as their available
space changes. Support keyboard adjustment when the divider is focused.
Persist the relative height per open asset through the editor's existing
workspace state. Older workspace files use a default split.

Group the viewport toolbar by navigation and projection, visibility, rig
tools, and preview settings. Use short visible separators, existing
Material Symbols and shared button states. Provide accessible names and
localized tooltips. Keep the viewport camera help over the lower left of the
image with a dark themed backing and readable contrast. Reflow the help where
space permits and preserve pointer input to the viewport under the help.

The model tree retains the source hierarchy, names and expansion state.
Use Material Symbols and distinguish bones, mesh objects and other transforms
by both shape and color. The **All**, **Bones**, and **Meshes** filters work
with node search. Keep matching ancestors visible for context and preserve
selection by stable node ID. Give the icons a short localized legend, make
the selection visible in the viewport, and expose **Frame Selection** from
the Model panel. A filter must not change the stored rig, selection, or
animation tracks that are currently editable.

The selected control uses Studio's standard transform arrows while the
move tool is active. Each colored arrow is an interactive X, Y, or Z handle
that restricts movement to that axis. Dragging the center keeps the existing
free move on the view plane. Share projection, hit testing, sizing, and
axis-drag calculations with the scene gizmo. Preserve control selection by
its shape, the existing rotate tool, and the marker override restriction.
Release commits through the existing rig command and Escape cancels the draft.
Draw only the selected control's arrows. Avoid per-frame work on hidden rows
or controls.

Verify the rendered desktop layout at wide and compact sizes in English and
Russian. Exercise the divider with pointer and keyboard, persist and restore
its proportion, check legacy workspace files, and verify independent
scrolling and search. Check type filters on rigged and imported models
including names that do not encode their type. Verify viewport selection,
Frame Selection, all three move axes, center dragging, rotate mode, Escape,
Undo, and pinned or marker-driven controls through the regular UI.
Exercise any supported touch entry to the same panel using the shared
platform controls. Re-run the Rig Graph pan and node-drag checks in Windows
Release to detect an interaction performance regression.

Update the Full Body IK article and Animation Authoring guide with a short
example locating a hand bone and moving a selected hand control along one
axis. Keep the existing navigation and verify the example and generated
offline catalog.
