# Preserve the active input and scene owner

- **Result**: in-contract

Review of the combined hierarchy and interaction changes exposed ways to overwrite unsaved scene edits. Opening the same prefab through the VR scene list and the hierarchy uses different IDs. Reopening from disk can replace a dirty inactive tab. A project change only checks the current scene. Switching tabs can also preserve a rename draft across documents with matching entity IDs.

A keyboard-enabled menu can enter a disabled submenu if all entries are disabled. Hovering a submenu then confirming via keyboard can execute a different parent action. Keep keyboard activation with the visible submenu and require a selectable row. Exercise real scene files and real menu input with the existing fixtures.
