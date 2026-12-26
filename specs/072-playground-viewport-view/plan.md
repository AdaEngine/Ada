# Implementation plan

Use the fixed Player bridge to expose authored camera information and apply the existing render debug mode on the transient editor camera. Build camera frames in the existing browser overlay from the live world matrix, projection and viewport. Retain marker compatibility for previously exported Players through authored metadata and negotiate native wireframe support independently. Keep the rendering mode, gizmo and grid options as editor commands, and sample real presented frames without reloading the project.

Store viewport options in browser preferences. Add an anchored View popover to the viewport toolbar using existing Studio controls. Synchronize settings at the accepted Player revision, handle frame and permission changes, and keep Play isolated from editor-only modes. Display scene count, viewport size and measured frame interval where available.

Render known Environment3D groups using the inspector's existing property types, labels and texture selection. Apply an edit to one nested key through the ordinary component transaction, preserving untouched values and authored defaults. Use current component schema and native codec constraints.

Add focused regression tests first for production overlay geometry, preference and Player delivery, and inspector fields and commits. Run the WebUI suites, localization and build, verify a current and older Player in Chrome, then exercise the WASM and graphics validation paths. Update the linked Studio Web article and browser guide before independent review.
