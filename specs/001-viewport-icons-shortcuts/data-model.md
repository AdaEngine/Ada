# Data Model — Viewport Icons and Tool Shortcuts

The runtime icon presentation includes a glyph choice independent of the existing Codable EditorGizmoKind. Its display size and authored color continue to come from the overlay entry. The existing entity mapping, position and explicit visibility rules remain authoritative. Keyboard bindings are transient tool properties and introduce no stored state.
