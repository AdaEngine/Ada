# Implementation Plan: Store asset install

## Summary

Connect the existing Store link, native picker and project package importers.
Use listing metadata to route the installation and leave ordinary ZIPs available.

## Technical Context

AdaEditor's macOS URL handler owns the handoff. Its existing Store client decodes
the public type and retains the fixed Store origin. Project and add-on imports
reuse existing package validation and staging.

## Constitution Check

The user confirms a destination before the package is downloaded or a project is
modified. No new archive format or permission model is introduced. Use existing
localized platform controls and test with disposable project files.

## Project Structure

- `Editor/Sources/AdaEditor/Cloud`: Store listing decoding and the macOS handoff.
- `Editor/Sources/AdaEditor/Tooling`: share the existing project asset and add-on
  setup with the handoff.
- `Editor/Tests/AdaEditorTests`: listing and project-import coverage.
- `Editor/Documentation/EditorGuide.md`: Asset Store guide.

## Validation

Run the Store, Studio CLI and localization checks. Inspect the dialog and check
the project files for supported and unsupported packages when a native build is
available. Use the existing contributor validation and independent review.
