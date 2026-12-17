# Playtest a game in Ada Studio

Use the desktop player to try a scene, see what the game is rendering, and
inspect a live object. Open a scene and choose **Scene Play** for a game inside
Studio, or run a local AdaScript target to open its own game window.
Both launch modes use the input actions configured in the project.

## Play, pause and inspect

Try these steps with the bundled `side-scroller-3d` example. The
[AdaScript gameplay recipes](doc:StudioAdaScriptGameplayRecipes) show how to read
its complete project files in Studio. Follow the example's README to prepare
its sound assets before testing Mute.

1. Start Play and use **Input** to play. Press **Shift–Escape** to release a
   captured pointer and reach the toolbar.
2. Select the pause icon. **Step** advances one normal simulation update. Use
   the speed menu to slow to 0.5× or speed up to 2× and resume. FPS continues to
   use real time at every game speed. **Mute** turns off this game's output
   until you turn it back on. Already playing audio is controlled separately
   from simulation pause.
3. Switch the mode control to **3D** and click a visible game object. Studio
   Inspector shows its current components. Use the eye to hide the gizmo while
   keeping the same selection. Try **2D** with a sprite scene to see a selection
   outline and inspect the front sprite in an overlap.
4. Choose **Select entity** to inspect a live entity without pickable geometry.
   Click empty game space in an inspection mode to clear the selection. Switch
   back to **Input** to resume game controls. Inspector works with the running
   game, so selecting, pausing and stepping do not change the saved scene.

Picking follows the order in which the cameras drew the displayed frame. When
a shader changes a drawable's visible shape, **Select entity** lets you choose
the exact runtime object from the list.

In a narrow viewport, **More** includes the other game controls and mode
choices. The game window keeps the size menu and **Stats** readily accessible.

## Open Stats

Click **Stats** during Play. Open sections for frame cadence, the scene, memory
and animation. Use Escape or the close button to dismiss the panel.

| Section | What it shows |
|---|---|
| Frame | Newly published game images per second, the mean time between them, and sampled main simulation CPU time. |
| Scene | Live entity count, render size in pixels, and issued game draw commands with submitted triangles and vertex references where measured. The overlay labels partial geometry when a GPU-generated argument prevents a complete count. |
| Memory | Resident memory of the process that is hosting the game, and game GPU allocations when the renderer reports them. A hosted play session shares Studio's memory figure. |
| Animation | Playing model and sprite animators and the number of instantiated meshes with skinning. |

Wait about one second for the first cadence sample. A paused game holds its last
sample. The game renderer can publish fewer images than the display refreshes.
Whole-frame GPU time is unavailable on render paths that can time only individual
passes. An unavailable or partial counter is labeled as such. When this run has
an associated Studio Performance target, click **Open Performance** for
[recording and detailed profiling](doc:StudioPerformancePanel).

## Try a different window size

In the separate game window, the width and height in the toolbar describe the
game content area. Open that menu and choose the project size, an HD preset,
the portrait preset, or **Custom**. Enter whole numbers and select **Apply**.
Choose Windowed, Maximized or Full Screen from the window mode menu when
available on your platform. Return to Windowed to restore its previous size.

The **Diagnostics overlay** option in [Build & Export](doc:StudioBuildExport)
can open Stats automatically for a local desktop AdaScript target.
