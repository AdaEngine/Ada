# Observe goal changes separately from streamed text

The transcript state selects the last goal ID when its events change. Only
a different ID invalidates the workflow presentation. The list no longer
subscribes to every mutation of the active session. Standalone transcripts
use the same projection. An empty session clears it.

The workflow test checks the first goal, a replacement and a session switch.
The original 40-row regression and its rebuild budget are unchanged. Strict
SwiftLint also required splitting existing calls and extracting the existing
owned cancellation check into a helper.
