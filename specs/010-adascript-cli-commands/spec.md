# AdaScript Commands in the Ada Studio CLI

- **Work item** `010-adascript-cli-commands`
- **Created** 2026-12-05
- **Status** Draft for approval

Let a project author declare a command in AdaScript and run it using `adastudio command`. A terminal launched inside the project can use that command without supplying `--project`.

## User Scenarios & Testing

### User Story 1 — Run a project command (P1)

An author saves a small AdaScript function as a command and calls it from a terminal while the project is open in Studio. The author can check an open scene, including edits that are still unsaved.

1. Given a saved `game scene-count` command and a project open in Studio, invoking `adastudio command game scene-count` from the project root or a subfolder returns the active scene's current entity count.
2. Given a terminal outside the project, `--project` selects the named project. Given two open projects, a command launched from inside one of them uses that project even if the other window has focus.
3. Given a saved update to the function, the next call uses the updated source without restarting Studio.

### User Story 2 — Discover commands and pass inputs (P2)

An author can find the available commands and use one from another script.

1. With the project open, `adastudio command` shows its command groups alongside the Studio groups. `adastudio command game` lists the group's commands with their descriptions, parameters and types. Neither listing calls a command body.
2. A command with a `message: String` parameter receives the whole value from `--message "Hello Ada"`. A JSON invocation exposes the returned value under `result` in the standard CLI report.
3. A missing, extra, repeated or ill-typed argument produces a nonzero exit and identifies the argument before the function runs.

### Edge Cases

- A closed project, a directory outside an Ada project without `--project`, and two ready Studio instances for the same project each produce an actionable error when a project command is requested. Studio never selects a different project based on focus or availability.
- Duplicate group/name pairs and use of reserved built-in groups produce diagnostics with the declaration locations. The conflicting command cannot be invoked.
- Invalid source or a script failure identifies the command and reports available source information. An invalid updated command cannot run an older version as a fallback.
- A command that uses scene context reports a missing active scene when there is none. Commands that do not request scene context can run with only the project open.

## Requirements

### Functional Requirements

- **FR-001** Project authors can mark a free function with `@command(group: "…", name: "…", description: "…")` in saved `.ada` sources under the project-local `Commands/` directory. This is an editor-side source root, excluded from game exports. Defining or listing a command by itself does not execute project code.
- **FR-002** Invocation uses `adastudio command <group> <name>`. A group is one or more dot-separated lowercase words, and a name is a lowercase word or kebab-case name. Each segment starts with a letter and may contain digits. Built-in group names and the `editor` namespace are reserved. Each project has its own command names.
- **FR-003** Without `--project`, the CLI looks from the current directory up to the nearest `.ada/project.json` and selects that project. An explicit `--project` takes precedence and denotes the supplied project's root. Commands that use a live workspace require exactly one ready Studio instance for the resolved project. Built-in group and operation listings remain usable from outside a project.
- **FR-004** Discovery reads the saved declarations and lists the command name, description and typed arguments for each command. A project with no command files still has access to the built-in groups. Discovery and execution observe saved additions, changes and removals on the next call.
- **FR-005** A command accepts required named `String`, `Int` and `Bool` arguments. Boolean values are `true` or `false`. `--project` and `--format` are reserved CLI flags. A command may return a JSON-compatible value or complete without a result. The terminal prints the value in text mode and exposes it in the standard CLI report in JSON mode. Errors produce the existing nonzero exit and diagnostics contract.
- **FR-006** A command may declare `editor` as its first parameter to receive the active scene snapshot. It can read the scene path, revision and entity count and request entity creation through the existing Studio scene capability. Scene edits commit as one undoable batch only after a successful return and while the original document, revision and request are still current. Script errors, timeouts and stale revisions leave the document untouched.
- **FR-007** The first release targets the live Studio CLI on macOS and Windows. Custom command execution uses the existing bounded editor scripting profile. Built-in command names, arguments and response formats retain their existing contract.

### Key Entities

- A **command declaration** is a named project-scoped function with a group, description, source location and argument signature.
- An **invocation** identifies one project, one command and its validated inputs. Its outcome is a returned value, successful completion without a value, or a reported error.

## Success Criteria

1. One saved declaration is enough to discover and run a command from both the project root and a nested directory with zero path flags.
2. An example command returns the correct live entity count before and after an unsaved scene edit. It returns the same integer through the JSON interface.
3. A process test with two open projects selects the project determined by the terminal directory and confirms that an explicit project path overrides it.
4. A command that stages multiple entities yields one undo step. An invocation that fails after staging leaves the original scene revision, contents and undo history intact.

## Assumptions

- The first release uses an already open desktop workspace so scripts can use the scene the author is editing. Running project commands with Studio closed would need a separate execution contract.
- Commands read saved AdaScript files and can work with unsaved scene edits. The `Commands/` folder is project-local and uses the existing rules for keeping editor executable sources inside the project.

## AdaEngine Design

The accepted [Studio CLI design](../../Documentation/Designs/studio-cli-releases-and-editor-commands.md) defines grouped live commands, workspace selection, and reporting. Extend that design during implementation. The AdaScript compiler owns the annotation and argument signature, Studio owns project discovery and execution, and the CLI uses the existing live workspace bridge. Reuse the bounded scripting and staged scene edit behavior described in [Studio Tools](../../Editor/Documentation/StudioTools.md). A declarative annotation makes discovery possible without evaluating the script. The planned `editor.addCommand` registration API describes a separate entry point that would require running registration code.

Proposed example for `Commands/SceneCount.ada`:

```ada
@command(group: "game", name: "scene-count", description: "Count entities in the active scene.")
func sceneCount(editor) -> Int {
    return editor.entityCount;
}
```

```powershell
adastudio command game
adastudio command game scene-count
adastudio command game scene-count --format json
```

Update the user-facing [Studio CLI guide](../../Editor/Documentation/CLI.md), linked from the [editor README](../../Editor/README.md) and included in Studio's offline documentation catalog. Document the minimal command, named arguments, project targeting, and error cases. Execute the documented example through a staged desktop CLI and refresh and check the offline catalog with `python Editor/scripts/update-offline-documentation.py --check` after regeneration. Exercise both supported desktop platforms, including the live workspace request and a failing invocation. This change has a terminal interface.
