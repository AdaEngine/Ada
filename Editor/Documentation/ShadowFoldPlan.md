# Shadow Fold — Plan for the First Playable Version

Shadow Fold is a platformer in which players build a path out of shadows by changing the device's fold angle.

In the first version, the player character crosses both inner screens and uses a portal to transfer objects from the outer screen. The result is one complete level. The playable prototype and validation results are in [AdaExamples/Fold](https://github.com/AdaEngine/AdaExamples/tree/main/Samples/Fold).

Players spot a gap, adjust the fold or move an object to create a shadow platform, then cross using the virtual joystick.

## 1. Establish clear rules for shadows

- Lamps and objects are attached to the two halves. Folding changes their relative positions, so shadows stretch, tilt, and move.
- A thin, bright edge marks a surface the character can stand on. The soft penumbra is decorative.
- The character passes through shadow platforms from below and lands on them from above.
- A moving shadow carries any character standing on it. If the support disappears, the character falls.
- Permanent platforms give players a place to stop, adjust the angle, and recover from mistakes.

The first version uses one hinge axis, one light per section, and simple convex objects such as cubes and plates.

## 2. Make the controls usable while folding

The left virtual joystick controls horizontal movement. The right side has a jump button and a contextual action to pick up, place, or transfer an object.

The angle changes continuously. In AdaEditor, use the slider or drag the hinge handle. Presets at 180°, 135°, and 90° make checks reproducible. The inner mode operates from 45° to 180°.

The joystick and buttons overlay the game view and keep their size as the device folds. On macOS, add A/D, Space, and dedicated keys for adjusting the angle.

Allow a jump for 100 ms after leaving an edge and buffer jump input for 120 ms before landing.

## 3. Connect the two inner sections

The game looks like a two-page spread rendered in perspective. The camera keeps both sides readable.

The character moves in surface-local coordinates. Crossing the hinge switches the active surface while preserving height and velocity. The seam itself stays traversable whenever there is support on both sides.

Both screens share one game world. Changing the angle, switching sides, or crossing between screens preserves the character, objects, and level state.

## 4. Give the outer screen its own challenge

Players can switch to the outer side from permanent safe platforms. Character movement and the inner simulation pause while outer-screen interaction continues.

The player moves an object into the marked area and presses the transfer button. The object passes through the portal and appears at the linked location inside with the same identifier and properties.

Inside, the transferred plate blocks light and casts a new shadow. The player then returns to the character and adjusts the angle to continue.

If the destination is occupied, the object stays outside and the portal displays the reason. A short animation connects the two sides when the transfer succeeds.

## 5. Build one level with three challenges

1. **Shadow bridge.** The character reaches a gap. The shadow is short when the device is open. Folding extends it to the opposite platform, letting the player cross and reach the first checkpoint.
2. **Hinge crossing.** Two shadow platforms sit at different heights. The player changes the angle to align them and cross to the second inner screen.
3. **Object from outside.** The final gap has no shadow platform. The player transfers a plate from the outer surface to create one and reach the exit.

The first playthrough should take 60–90 seconds. A checkpoint saves the character's position, the fold angle, and the object states. Falling triggers a quick recovery within the same game world.

## 6. Implement the shared technical foundation

- Keep `DisplayLayout` as the geometry of available regions. Add a separate `FoldPose` with the angle and active side, plus stable identifiers for both inner surfaces and the outer surface. Track the physical pose independently of window size.
- Attach objects to surfaces with a local position and orientation. Expose pose data and component settings to Swift, AdaScript, and the Inspector.
- Project convex objects onto the screen planes on the CPU. Use the same result to draw the shadow and generate the platform outlines.
- Handle changing shadows with a kinematic character controller that checks movement between the previous and new positions. Apply platform motion before moving the character.
- Extend the scene view to support multiple gameplay surfaces in one runtime. Keep using `CompanionPanel` for supplemental UI.
- Add a stable finger-contact identifier alongside the event ID and preserve it through every input layer. Joystick movement, jumping, and object controls must work independently.
- Save the new sample as a standalone `Fold` project with a `.ascn` level, `.ui` controls, and AdaScript challenge scripts.

## 7. Verify the mechanics before polishing

The first milestone is a character standing on a shadow platform that moves in sync with the rendered shadow as the player smoothly changes the angle.

Then verify the following behaviors.

- Landing, moving on sloped shadows, and losing support
- Wall collision while a moving shadow carries the character
- Crossing the hinge in both directions
- Using the joystick and jumping together, touch cancellation, and focus loss
- Transferring an object once and rejecting a transfer when the destination is occupied
- Restoring a checkpoint and reopening a saved project
- Preserving game-world state while folding and switching sides

The automated scenario reproduces angle changes, movement, jumping, and transfers with an explicitly selected game world. Verify that the shadows line up with the platforms in the running app.

Then add a light paper diorama, deep blue shadows, warm lamps, and an expressive character. The promo opens with the shadow moving under the character's feet, then shows the crossing and the object from the outer screen.

At the time of writing, the target for the day was the single level and a short video. The new scope is substantially more complex than the first demo. Reestimate the polishing work after verifying the moving shadow platforms.

## Project boundaries after the move

All game code lives in `AdaExamples/Samples/Fold/Sources/FoldGame`, including FoldPose, components, ShadowPlatformerPlugin, simulation, rendering, and controls. The project has its own SwiftPM executable, `Fold`, as well as resources and Swift Testing tests. The editor uses regular Run and Swift Preview (`FoldGameView`). The move removed ShadowLevel detection and the game-specific Play Mode.

The engine retains the shared DisplayLayout, AdaptiveSceneView, CompanionPanel, VirtualJoystick, and input fixes. Configure VirtualJoystick through Swift or .ui, including dimensions, radius, dead zone, colors, and separate opacity for the base and handle before and after dragging starts.
