# Acceptance Walkthrough · Lighthouse Island

1. In a staged desktop build, start with a fresh profile. Verify the difference between usable Codex, an agent requiring setup and no local agent. Skip optional choices and open a project.
2. Create `Lighthouse.canvas` and `Lighting.canvas` via **New File → Canvas**. Open a scene beside them. Edit, save, close and reopen each board from Files. Check named tabs, repeated open focus, independent content, Save All and the close behavior for dirty documents.
3. On `Lighthouse.canvas`, paste text, an image and a URL, import a Markdown document and GLB, and edit a rules table. Make a linked Context node and reuse it across two output nodes. Reopen the board and check those links.
4. Generate an image through a configured image route and a lighthouse GLB through the built-in generator. Exercise an incompatible input, failed request, cancellation and superseded result with reproducible fixtures. Where credentials permit, separately capture a live Codex image result without recording credentials.
5. Create a scene draft with the shared Context and GLB. Preview it, save it and open the resulting `.ascn` in the workbench. Verify the camera, light and lighthouse reference. Insert that GLB into a separate existing scene and undo placement. Exercise a stale scene revision and a failed save.
6. On Windows and macOS, capture the board and first-run states with English and Russian. Exercise keyboard-only input, focus, narrow windows and native clipboard formats. Record which checks used a fixture, live provider, staged desktop build or CI.
