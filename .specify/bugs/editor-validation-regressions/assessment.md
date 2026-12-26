# Restore Inspector switching and in-process VR Build and Run

- **Result**: in-contract

The file Inspector is absent after switching from a text document to a scene
and back. The right sidebar observes the document kind, but its contextual
panel erases the type of the child. Verify that returning to the file restores
the file panel and that ordinary edits retain the scene Inspector panel.

On macOS, the immersive workspace installs an in-process AdaScript launcher.
Selecting visionOS also satisfies the standalone Apple device build predicate,
which takes priority over that launcher. Verify that Run starts and stops the
in-process session, and that Build reports an invalid saved source. Keep device
build routing for the standalone workspace.
