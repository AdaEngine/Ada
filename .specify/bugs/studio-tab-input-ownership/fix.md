# Keep edits and input with their owner

Match open scenes by canonical file URL before reading disk. The VR scene list and the hierarchy share this lookup. Use all observed save states to authorize project changes and leave the scene-list guard scoped to the current document. Cancel inline rename when the hierarchy switches documents.

Only a selectable keyboard row can open a submenu. Pointer navigation updates the parent selection, and newly mounted keyboard-enabled menus own keyboard input until they close.
