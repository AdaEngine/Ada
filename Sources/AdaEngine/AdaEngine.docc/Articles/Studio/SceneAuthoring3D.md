# Author a 3D scene in Studio

Create a patch of ground, frame a moving shot and key a spray effect in the same scene. Start in the desktop 3D viewport with a writable project open.

Hover over an icon in the Scene View toolbar or focus it with the keyboard to read its action. **Tools > Terrain** opens the terrain dock. The green mountain and purple mesh brush open that dock for the corresponding edit. Use the bone icon beside the shading menu to show or hide the skeleton overlay. A highlighted background marks an active tool.

## Fly through the Scene View

Hold the right mouse button and move the mouse to look around. Fly with **WASD** and move down or up with **Q** or **E**.

- **Hold the right mouse button and roll the wheel** to change flight speed without moving the camera. The amber gauge shows metres per second. A new view starts at 8 m/s. Roll up three notches to reach 16 m/s, or down three to halve the speed. Release the button to keep the new speed in that view. Hold **Shift** for a temporary fourfold boost.
- **Roll the wheel alone** to move along the viewing direction. The blue magnifier shows the net distance moved during this scroll in metres. For example, roll up three notches and back one to move two metres forward. The distance starts over when the gauge disappears after one idle second.

These controls move the desktop editor view. They leave the scene camera and its animation keys untouched.

## Sculpt and plant

1. Open the entity picker and choose **3D → Terrain**. Allow the heightfield to finish loading. Select it in the hierarchy and choose **Edit Terrain** in the inspector.
2. In **Sculpt**, raise a mound with a small brush. Undo a stroke and redo it. Press Escape to cancel an active stroke. Press Escape again or choose **Finish editing** to leave the tool.
3. Choose **Meshes** in the Inspector, then **Add Model…** in **Models**. Pick a self-contained GLB or VOX file. A new palette starts empty. Bring your own models, such as a rock and a tuft of grass. Keep the terrain manifest and the model files together.
4. Choose the rock and check its path under the thumbnails. Choose **Paint** and drag on the terrain. Add the grass model and paint over part of the same patch. Use **Erase** with grass selected. The rocks stay in place. Undo to bring the grass back.
5. Adjust radius, density and spacing above the palette. On a heightfield, lower spacing and raise density for closer cover. Open **Placement** to set the scale range, maximum slope and seed. Close the panel with its close button or press **Placement** again. Disabled fields do not affect that tool. Choose **Done** before selecting a camera.

To reuse a model in the open scene, choose **From Scene**, select the owner and check the file path. **LOD 0** is the original model. Other numbers match the alternatives on its Model 3D component. Only self-contained GLB and VOX files inside the project assets can be added. If a level is missing, check its file format. Choose **Add to palette** to copy just the selected level as a static prototype. The original scene entity stays in place. The copy does not switch levels with distance or follow later changes to the source.

Use the left tool strip to switch to sculpting or material painting. **Textures** opens the terrain material layers. Return to **Meshes** to place models. On a heightfield, hover over **Rotation** or **Offset** to inspect the controls and click to keep them open. Set random spin to zero to give every new instance the same heading. Enable **Align to normal** to follow the slope. A positive height offset lifts new instances above the surface.

Terrain and Animation share the bottom of the desktop workspace. Drag the divider to resize it. Switch tabs to see the other tool without covering more of the scene. The palette belongs to the terrain resource. Existing projects keep their models. See <doc:StudioTerrain> and <doc:Terrain>.

## Compose a shot

Select **Camera 3D** and choose **Create clip**. The camera track belongs to the current cinematic sequence. No separate Animator entity is required. Open **More** on the transport row and set the sequence duration to at least four seconds. The same menu contains sequence creation, cuts, cues and render settings.

1. With preview stopped, frame the first pose in the 3D viewport. At zero seconds press **Key from view**.
2. Move the playhead to four seconds. Stop preview to return to the free camera, move to the second view and press **Key from view** again.
3. Choose the first key and select **Linear**, **Smooth** or **Hold** for the outgoing segment. Preview at two seconds. Linear motion puts the camera halfway between the positions. Hold keeps the first pose until the next key.
4. To switch shots, select a second camera, position the playhead and use **Add Camera Cut**. A cut at a given time selects that camera immediately. **Stop** returns to the editor view.

Drag along the time ruler to scrub. Zoom around the playhead to separate close keys. Select a diamond on the position or rotation row and edit **Selected key** in the camera Inspector. These rows share a pose and time. Rotation uses degrees. Changing a position leaves rotation intact.

Re-keying updates the pose at the current time. The sequence duration field rejects a range that would lose keys. Once a camera has two keys, use **Clip start (s)** to move the track or **Retime keys (s)** to stretch the interval between its first and last keys. A cut at the first key moves with that start. Other cuts stay in place. Previous and next frame step at 30 frames per second. Previous and next key select neighboring poses on the selected camera.

## Mount a camera beside a wheel

Give the hub a transform that moves with the suspension. Place the spinning tyre below the hub. Keep the camera outside the assembly.

```text
Vehicle
    Hub       follows suspension
        Tyre  spins
    Spray
Camera        position from Hub, orientation from Vehicle
```

With a keyed camera selected, pick **Hub** under **Follow position** and **Vehicle** under **Orientation**. The keyed offsets are expressed in that frame. Select **World** for fixed axes. The editor requests the reference pose at each key time when you change the binding. Without a project time sampler it uses the current scene transform. For a moving rig check the framing at each key after rebinding.

## Time an emitter

Choose **3D → 3D Particles**, select **Spray** and move the source to the contact point. Use **Key emission** at the start of the splash. Edit the key in the 3D Particles lane. For a single burst set the rate to zero and the burst count to 16. A second key can change rate and size over time. Play through the key to fire the burst. Scrubbing only samples continuous values.

A standalone emitter uses manual timing. Projects with contact logic can gate the effect when the wheel leaves the water. Contact detection depends on the project. See <doc:EngineParticles3D> for the simulation controls.
