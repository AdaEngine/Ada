# Bug Fix: Storm Pass keeps the checkout when opened in Studio

- **Slug**: storm-pass-studio-package
- **Date**: 2026-12-21
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

The checkout already supplies AdaEngine and its local dependencies. Name the relative package explicitly so that Studio can identify it when it checks the manifest. Declare the executable's engine product up front.

## Changes

- Showcases/StormPass/Package.swift uses a package-relative engineRoot constant and removes the duplicate Git requirement. No global repair rules or engine dependencies change.
- Showcases/StormPass/.gitignore leaves Studio workspace files and local build state out of the project.

## Tests Added or Updated

Editor/Tests/AdaEditorTests/StormPassPackageTests.swift runs the production manifest editor on the showcase package twice. The original form failed and the new manifest remained identical on both opens. Focused Swift Testing used the production editor source and a copy of the showcase manifest in an isolated package.

## Validation

The SwiftPM package dump now reports a single local engine dependency. A Windows debug build from the showcase succeeded. See test.md for Studio reproduction.
