# Implementation Plan — AdaScript CLI Commands

## Summary

Extend the authenticated live workspace command bridge. Resolve the project root in the CLI and discover saved command declarations in Studio. Run the chosen AdaScript function with typed inputs, a detached scene context when requested, and a bounded Gravity callback. Apply successful staged scene edits through the existing document transaction.

## Technical Context

Swift 6.2 language mode, AdaScriptCompilerCore for declarations, AdaScripting for execution, and the AdaEditor package for project selection, transport and scene edits. Windows and macOS are the live desktop targets. The command catalog is project-local, read from saved files for each request and sorted for stable output.

## Constitution Check

The approved specification covers the CLI contract, desktop platforms and user documentation. Implementation uses real Swift Testing fixtures and the existing compiler, workspace and document paths. User documentation is the Studio CLI guide linked by the editor README and included in the offline documentation catalog. There is no editor UI change. Independent review follows recorded test and platform evidence.

## Implementation

- Extend project resolution only for live commands. Preserve built-in parsing and list behavior. Route project command discovery and named argument values through the existing request protocol with explicit internal dispatch.
- Parse function declarations with the compiler syntax facilities. Load a project-local command root, reject invalid identifiers and conflicting public names, and validate scalar inputs before evaluation. Resolve the selected module and its explicit imports using existing module rules.
- Reuse the restricted AdaScript execution components, detached value conversion and staged entity bridge. The workspace verifies deadline, scene identity and revision and applies the entire batch through production history.
- Update the durable CLI design and user guide and regenerate the offline catalog. Run the published example in a staged desktop executable. Exercise root and nested lookup, explicit selection, multiple projects, invalid input, saved updates, latest scene state, and failed/undoable edits.

## Validation

Use focused compiler and AdaEditor tests, followed by contribution checks. On both desktop hosts exercise a real CLI-to-workspace request with valid and invalid invocation. Report unavailable host evidence explicitly. Verify the offline catalog and run independent review against the final source and report.
