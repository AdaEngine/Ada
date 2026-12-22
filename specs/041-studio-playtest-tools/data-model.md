# Playtest Tools State

- **Player.** One local controller is attached to one game world and optional window. It starts at Input and 1×. It owns pause, step and control visibility. Finish releases the previous audio gain, selection, sampling and world/window bindings.
- **Stats.** A frame sample carries the time and size of a newly published game image and optional metrics with explicit availability. Pausing snapshots existing values. Hiding or detaching Stats stops its probes. Sampling restarts on resume and does not span an old generation.
- **Selection.** The presented frame supplies game-camera and spatial picking data. An optional runtime entity ID determines the read-only Inspector snapshot and marker. Game-world replacement, deletion and Stop clear stale IDs. The IPC bridge associates the snapshot with the existing Windows session.
- **Window.** The game toolbar sees current content size and available native modes. The last valid windowed size is remembered in run state. The custom draft can contain incomplete or invalid values without changing the window.
