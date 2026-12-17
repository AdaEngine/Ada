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
