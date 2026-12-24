# Bug Assessment: Missing mountain brush

- **Slug**: storm-pass-mountain-brush
- **Created**: 2026-12-24
- **Source**: BrushCheck screenshot from the user
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

Select Valley, Meshes, Paint and move over the ridge from (-708.92,455.719,-844.792). The imported source covers only X [-512,511], Z [-256,767]. The preview independently renders the ridge. Reproduce in the editor world with real source files, then extend the demo source using the rendered grid. Preserve existing edits and verify hover, stroke and readback. No UI or general brush contract change.
A native window test after extending the grid also reproduced alternating camera residency. SceneView_Camera temporarily suspends its render target while the authored Camera remains at the rover. The distant cameras compete for the same query geometry allowance.
