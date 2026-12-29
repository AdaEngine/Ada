# Implementation Plan: Project Dependencies in the File Tree

- **Work item** `079-project-dependencies-tree`
- **Specification** [Approved behavior](spec.md)
- **Target** Desktop Ada Studio on Windows, macOS, and Linux

## Summary

Show the reachable AdaScript library graph below the ordinary Files rows. Keep library rows separate from authored file indexing. Open only validated declared source files through read-only workbench documents with stable package and source identities.

## Technical Context

AdaEditor is a SwiftPM target using Swift 6.2 language mode and AdaUI. AdaScriptCompilerCore already validates and orders locked libraries without fetching them. Desktop startup may prepare the projection off the UI actor with the other file snapshots. Store only navigation preferences alongside the existing folder preferences. The library graph and storage remain owned by the existing manager.

## Constitution Check

Design approval is recorded against the reviewed revision. The owning target implements and tests the behavior on real projects. Platform and workflow evidence will distinguish executable checks from unavailable hosts. The user guide and its offline snapshot ship with the code.

## Project Structure

- `EditorProjectDependenciesTree.swift` projects the lock into stable, read-only navigator rows and reads one validated source when needed.
- The sidebar model owns expansion, selection and reveal. Startup and the existing file refresh supply the snapshot; successful library management operations refresh it in the active workspace.
- The desktop sidebar reuses the ordinary folder disclosure, selection and menu styles. Managed rows expose a browse or management action and never become file mutation targets.
- Native localization and workbench guides describe the shipped path. Tests live beside the existing project tree and library tests.

## Validation

Use real temporary project files and the existing library provider fixtures for installation and restoration. Record Red, Green and Refactor for projection and workbench behavior. Exercise the sidebar through the AdaUI event and rendering path, including a selected source and a recovery state. Run Studio localization, DocC guide, offline snapshot and applicable Ada contributor checks. Capture Windows results and identify any unavailable desktop hosts. Review independently after convergence.

## Documentation

Update the existing AdaScript Libraries and Studio Guide articles and the workbench contributor reference. Keep the existing DocC topics and Studio Guide offline entry. Exercise the guide's `example.gameplay` sample through a fixture that exposes the same manifest and source layout, including the user path to restore.
