# Bug Fix: Serialize the Mesh Terrain authoring suites on macOS

- **Slug**: macos-mesh-terrain-suite-flakes
- **Fixed**: 2026-12-28
- **Assessment**: ./assessment.md
- **Status**: applied

## Changes

The macOS Mesh Terrain step now runs with `--no-parallel`, matching the Windows
and Ubuntu jobs. Both the authoring trait and the existing 48-test selection remain
active. The test implementations and readiness deadlines are unchanged.

## Local verification

A YAML parse confirmed that the workflow still calls the same SwiftPM command
with the same trait, headless environment, and filter. The scheduling flag is
its only behavioral change.
