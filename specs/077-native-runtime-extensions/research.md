# Research

## Package registration

Use the existing ZIP picker and `StudioArchive` decoder with native-extension limits. The legacy installer owns a 512 KiB text package contract and a fixed Steamworks receipt, so use a separate validator with a dedicated manifest name. An explicit project inventory makes copying and exporting deterministic. Keep local approval alongside other machine preferences.

## Module projection

Use the existing `@<id>/api.ada` resolver. Generate a distinct public class namespace per extension and typed static methods within it. This preserves separately imported namespaces without changing AdaScript's existing flat function lowering. Give diagnostics and completion a canonical generated module and use the exact same declaration model in the game. A class symbol conflict follows the ordinary module graph error path.

## Runtime and ABI

Use a SwiftPM C target for struct layout, Windows symbol lookup and checked data transfer. The Windows loader is called only by a game session. Pass a host-owned bounded result buffer for UTF-8 output and a tagged scalar structure for other results. The C boundary executes each invocation once. Serialize application calls, optional ticks and teardown as one runtime session.

## Startup and export

Extend the existing portable player path. Copy verified payloads to its private Window Play area before initialization. Portable export stages enabled inputs before the staged project is compiled and atomically published. Generate wrappers from the staged inventory to avoid a second copy in PlayerSources. The in-editor play path reports that enabled native extensions require Window Play. A script reload keeps the already loaded extension snapshot.

## Alternatives

An editor-loaded DLL would execute project code during browsing or authoring. A process-global VM dispatcher would mix lifecycle state across sessions. A new flat global per package would collide with existing AdaScript and Steamworks names. The approved boundaries avoid these dependencies.
