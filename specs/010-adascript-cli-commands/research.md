# Research — AdaScript CLI Commands

- The CLI already uses an authenticated local request files protocol and uniquely selects the canonical workspace path. Command discovery currently uses static built-in groups.
- AdaScript's syntax facilities parse declaration annotations, function types and source locations. The runtime resolver lowers annotated sources into Gravity modules and preserves diagnostics for included files.
- The Studio tool runtime bounds user callbacks and supplies detached scene metadata. Its bridge stages entity creation without mutating editor state. The live document host owns undo.
- Studio already regenerates user documentation from the CLI Markdown guide. Use the existing editor README as navigation.
