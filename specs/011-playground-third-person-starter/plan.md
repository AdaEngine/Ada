# Implementation plan

## Contracts

The approved specification covers the browser Playground. Keep the 3D starter in the existing snapshot factory used by Create and the assistant. The web build stages the model, notice and AdaScript source with the shell. New snapshots include their own portable copies, including input bindings, controller data and scene references. The 2D and Valley fixtures retain their own factory paths.

The controller runs in AdaPlayer using an AdaScript system, authored transforms and scoped input. The player root owns movement, gravity and the saved spawn. A separate camera follows the root using the orbit state. The floor dimensions match the controller's bounded ground test.

Track scene edits in the agent tool execution path using accepted snapshots and stable scene object IDs. Request an edit preview while the run continues and reuse the revision-aware Player queue. Scope progress to the open document, active run, and accepted editor frame. Use the existing Player editor projection to return an on-screen target and existing viewport status chrome to display it. Preserve focus, selection, the free camera, approval, Undo and saved data paths.

## Validation and guide

- Record behavioral Red, Green and Refactor for default Create, ZIP portability and two staged agent edits through the owning JavaScript suite. Exercise completion, stale frames, rejected changes, and Stop in those tests.
- Compile and lint the generated AdaScript using the native project validator and inspect EN/RU messages through WebUI localization and build checks.
- Serve an exported AdaPlayer and WebUI locally on separate origins. Exercise Edit, Play, movement, orbit, jump, restart and project round-trip. Use a controlled assistant response to add two sets of geometry and verify the live marker and camera behavior. Retain normal/narrow screenshots and runtime diagnostics.
- Update Browser 3D starter and the Studio Web guide. Link the guide from the AdaEditor Guide. Regenerate and check the offline catalog while retaining existing changes.
- Run the contribution review profile and obtain independent Ada review using the approved spec, production diff and retained validation results.
