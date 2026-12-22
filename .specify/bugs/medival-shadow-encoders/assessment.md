# Excess shadow pass boundaries in Window Play

- **Result**: in-contract

In the Medival Valley siege, the main geometry pass reaches a single
encoder on Apple Metal, while the directional shadow pass typically uses
eight render and eight index encoders. Compatible uniform-only graph
masks appear to break the shadow batch. Reproduce in Release by pressing T
and collecting ADAENGINE_SAGA_TRACE_GROUPING=1. Preserve every draw,
alpha mask, depth test, resource lifetime and attachment boundary.
Investigate the existing shadow grouping hint in ShadowBatchEncoder3D
and check the encoder count in a captured trace. Keep textured graphs
and unsupported pipeline configurations on the existing fallback.

The same fragmentation appears in the main and motion passes when a
temporal camera uses a depth-only attachment. The temporal trace has
140 render encoders for 140 draws in each pass. Check both kinds of
depth attachments, the motion pass with a reactive mask and all existing
load/store boundaries. Keep the existing camera settings and draw order.
