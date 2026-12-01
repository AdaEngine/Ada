# Pose characters with Full Body IK

Use named controls to pose a skinned character. The Full Body IK node solves
several contacts together, so reaching with a hand can turn the torso while
the feet hold their targets.

## Create and pose a rig

To start with the bundled Quaternius mannequin, open the scene entity picker
and choose **3D → Humanoid Rig**. Studio places the character, saves its own
linked rig file, and opens the Rig Graph. Select **Right Hand** and drag the Y
arrow to raise the hand while both foot goals stay pinned. Save the rig and
scene. The **3D Character** template places the same model with its skeleton
for projects that want to set up the rig later.

For an imported model, set up the rig from the Animator.

1. Open a rigged GLB or glTF in the desktop Ada Studio workspace. Choose
   **Animator → Rig Graph** and create a `.rig3d` under your project assets.
2. Select **Full Body IK** and choose the root bone. For a humanoid, choose a
   pelvis or a shared root that is an ancestor of both legs and the spine.
3. In **Model**, choose **Bones**, search for the hand by name, and select it.
   **Frame Selection** brings the bone into view. Choose **Add Control**. Give the
   control a name and assign its **Driven Bone** in the inspector. Repeat for
   both feet. Adding a control from a selected bone starts it at that bone.
4. Enable **Pin Target** for each foot. Set **Rotation Weight** to `1` if the
   foot should keep its orientation too. A contact offset places the goal
   at the sole when the imported bone origin is at the ankle.
5. Select the hand control and choose **Move Rig Controls**. Drag the green
   Y arrow to move the hand up along the viewport's world Y axis. Drag the
   center to move it in the view plane. Escape cancels a drag. For precise editing, enter its
   position or quaternion in the inspector and press Enter. With a movable
   root the torso and hips can move to help the hand reach. Each foot stays
   within its configured tolerance when the combined pose is feasible.

Drag the divider between **Controls** and **Model** to resize their lists.
After focusing the divider, press Up or Down to adjust the split. Choose
**Meshes** to find geometry or **All** to see it alongside bones and other
nodes. These filters also work with the node search.

The graph feeds the base pose and rig targets into **Full Body IK**. The result
drives the skinned character. To preview the input pose directly, connect
**Base Pose** to **Character Pose**. Reconnect the solver output to restore the
solve. A broken connection leaves the last valid preview visible and blocks
Save until repaired or reverted.

Drag between the colored sockets on the edges of the nodes to connect them.
Scroll over the graph to zoom around the pointer, or drag with the middle mouse
button to pan. **Fit** recenters the graph and adjusts its zoom. The **−** and
**+** buttons zoom around the center. Hover over a toolbar icon to see its name.

## Add a ready-to-pose mannequin with the agent

Open a writable scene in desktop Studio. In Build mode, ask an agent that
exposes the placement tool, “Add a humanoid rig to this scene.” The new
character has hand and foot controls, pinned feet, and its own saved rig.
Save the scene to keep it. Hosted Ada AI exposes the command when its server
catalog includes the desktop `editor_scene/add_humanoid_rig` action.

For a direct MCP call, read `editor.scene.get`, then pass its revision to
`editor.scene.add_humanoid_rig`. Replace `REVISION_FROM_SCENE_GET` with the
value returned by the scene tool.

```json
{
  "path": "Assets/Scenes/Main.ascn",
  "expectedRevision": "REVISION_FROM_SCENE_GET"
}
```

Omit `path` to use the active scene. Pass `parentID` for a parent from that
scene, or leave it out to place the mannequin at the root. The response gives
the new `entityID`, current scene `revision`, and the project-relative
`modelPath` and `rigPath`. Use `rigPath` with `editor.animation.rigInspect`
to read the controls. Placement is one scene edit, so Undo removes the
entity and its binding together. Studio keeps the project assets for Redo.

## Key a reach and play it in a scene

Open **Rig Keys** and create an animation or open an editable `.animlib`.
Select the hand control and choose **Key** at the start of the clip. Move the
playhead, move the hand, and set another key. **Auto Key** records the value
on release. Without Auto Key, choose **Key** or **Revert** before moving the
playhead. Moving and rotating a control record separate position and rotation
channels. Select a channel row to edit just that channel. The timeline and
viewport share a playback clock, including the last frame of a looping clip
when paused.

Save the rig and animation explicitly. Open the scene containing the compatible
model, return to the rig inspector, select that model in **Scene Target
Bindings**, and choose **Bind Rig to Scene**. Bind a static external scene
marker to a pinned control to hold a contact in world space as the model owner
moves. Unbound controls use model-space values. Marker entities must be outside
animated model subtrees.

## Tune the result

Position and rotation weights control which channels the solver tries to match.
Pins give the enabled channels priority. Bone settings can resist rotation,
bias a bend, limit rest-local angles, or exclude a joint from direct adjustment.
Non-root offsets and scales retain their input values. Increasing iterations
can improve tough poses and increases CPU cost. Inspect the goal errors when
targets exceed the rig's reach or limits. Participating transforms must be
rigid or use positive uniform scale.

## Drive controls from Swift

Load an `AnimationRigResource` or decode an `AnimationRigGraph`, then install it
on a `SkeletalAnimationPlayer` with `setRigGraph(_:)`. Set an instance-local
target with `setRigControl(_:input:)` by stable control ID. A nil input clears
the override and resumes the sampled or default target. An input with a nil
target disables that goal for this evaluation. Read `rigDiagnostics` for
model-space position and angular errors. `Model3DSource` loads configured rigs
and resolves scene marker targets before publishing the pose and skin palette.

For individual two-bone and FABRIK chains, see <doc:AnimationIK>.
