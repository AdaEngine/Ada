# Desktop toolbar and active response

Status **Accepted on 2026-11-29.**

Add a small gap between the macOS window controls and the project switcher. Use a 7-point corner radius for the compact project search and keep the shared radius for neighboring controls. Give the existing chat Stop button a permanent Studio danger fill at 30% opacity during a request, with an opaque icon and visible focus, hover and pressed states.

While the open conversation is running, present a compact three-dot progress indicator beneath its latest transcript content. Use the existing muted text color and an accessible **Working** status. Use a static pattern with reduced motion. The three dots replace the composer activity icon independently of agent connection status. The Stop action remains in the composer and interrupts the same active run. Remove the transcript indicator on completion, failure or cancellation and keep it out of other sessions. Let the transcript's existing bottom-following behavior handle its appearance.

The empty area under the last line of a source file is the workbench viewport. It continues to fill its pane so scrolling, editing and opening a longer file use the same layout.

Verify the short and narrow toolbar, existing search and project switcher actions, in-progress and idle states, and that Stop still cancels the run. Check the indicator with English and Russian, with reduced motion, and after switching to another conversation. Explain where the waiting indicator and Stop action appear under **Sessions and execution** in `Editor/Documentation/AgentInterface.md`, retaining its existing guide navigation. Regenerate and check the bundled catalog with `Editor/scripts/update-offline-documentation.py --check`.
