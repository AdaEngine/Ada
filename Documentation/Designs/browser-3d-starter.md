# Browser 3D starter

Create opens an editable 3D starter with a humanoid, test ground, procedural
sky, directional light and perspective camera. Play follows the humanoid from
behind with keyboard walking, Shift running, jumping and pointer orbit. The
mannequin plays in-place idle, walk, jog and airborne clips from the bundled
GLB. The controller owns displacement and selects the imported playback state.
The controller, authored entities, input bindings and mannequin are part of the project. The
assistant uses the same starter when it creates a 3D project. Create also offers
the 2D project and ZIP upload. Saved Valley of winds projects open from My projects.

The Player draws editor guides on the ground plane of an empty `game3d`
project. Thin lines mark world units. Colored lines identify the X and Z axes.
The editor projects the guides with the live camera and redraws them on camera
motion and resize. They are presentation-only and appear during editing while
no visible pickable geometry is present.

The browser editor presents committed agent scene stages during the turn. It
uses the active scene revision and current editor camera for an in-viewport
status anchor that points to a visible, changed object. If a target is
unavailable, the status uses fixed placement. Approval, saves and Undo use the
project's existing paths. Play presents the authored gameplay.

Validate the 3D and 2D starters through project creation and open an existing
Valley of winds project. Check the
character controls, the Stop transition, and ZIP round-trip. Check two staged
agent edits, camera motion, resize and cancellation in the browser viewport.
See the [Studio Web guide](../../Editor/Documentation/StudioWeb.md).

## One-prompt adventures

The [third-person creation contract](../../specs/046-playground-one-shot-3d/spec.md)
adds a short first Build turn for fresh single-player browser projects. The
starter remains the undo point. A model selects a bounded example recipe and
the browser prepares named scene objects, controller, HUD, effects and local
audio as one validated project edit. Ask, generation checks and cancellation
apply before commit. Play checks and timing qualification are separate.
Ordinary project creation, attachments, explicit skills and existing games
retain their normal authoring paths.

### Store assets before generation

The [Store selection contract](../../specs/050-playground-store-first/spec.md)
applies to the first single-player 3D Build turn. Example inspection selects
roles against a versioned public CC0 snapshot. Explicit role lists support
ordinary authoring. Selection includes the intended use, source file, revision,
dependencies and any conversions. The browser requests individual files from
the Playground origin by digest. It tries compatible alternatives and reports
failed downloads independently from absent or unsuitable roles.

Refresh the snapshot outside a turn. Check the listing is still public, free
and CC0, inspect the archive and retain only inert GLB, PNG and PCM WAV files.
Review rig clips, bounds, texture dependencies and conversions in the player.
Update the digest-pinned archive and index together. The build rejects
unlisted members. Catalog descriptions and executable package files never
enter the agent workflow. Deployment must include the emitted `store/` tree.

Stage media, licenses and game changes in one validated transaction. Bind
the selected rig's clips to movement and the artwork to live game state.
Silence omits audio. Store-only media prohibits generated replacements.
Keep the starter as the undo point and retain no dependency on remote URLs.
