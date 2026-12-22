# Install an Ada Store asset from the browser

## User Scenarios & Testing

### User Story 1 - Choose where to install a Store asset (Priority: P1)

From an asset's Store page, a user opens Ada Studio from the asset link, reviews
the title, publisher and license, and chooses where to install the package.

**Independent Test**: Open the asset link on macOS, select a disposable project,
and verify that the expected asset files or add-on appear in that project.

**Acceptance Scenarios**:
1. Given an Ada asset bundle, when the user confirms an existing project, then
   Studio imports the bundle with the existing asset importer.
2. Given a Studio Tool ZIP, when the user confirms an existing project, then
   Studio installs it through the existing tool installer and Studio Tools
   permissions workflow.
3. Given a supported project template, when the user confirms a new destination,
   then Studio imports a new project with the existing portable project importer.
4. Given cancellation or an unsupported package, then Studio leaves the project
   files intact and offers the existing save flow if installation failed.

## Requirements

- **FR-001**: The browser supplies the public asset ID via the existing Store link.
- **FR-002**: Studio fetches the listing from its configured Store and starts
  downloading only after the user chooses the project or requests the ZIP.
- **FR-003**: The native entry point is the existing macOS Store URL handler.
- **FR-004**: Installation uses the owning package validators and protects
  existing project files and tool permissions.
- **FR-005**: The original browser ZIP download stays available, including for
  packages the native importers cannot open.
- **FR-006**: The dialog and errors use existing AppKit controls and the Studio
  language setting for English and Russian. The approved visual is the project
  selection preview shown in the request conversation.

## Success Criteria

- **SC-001**: A supported bundle adds the expected files to a disposable project.
- **SC-002**: An unsupported or conflicting archive leaves existing files intact.
- **SC-003**: The listing type selects its intended importer, and a valid add-on
  uses the existing tool version and permissions workflow.

## User Documentation

Update the Asset Store section in `Editor/Documentation/EditorGuide.md`, linked
from `Editor/README.md`. Describe the install handoff, the three supported
package kinds, and the alternative ZIP download. Validate the example with real
temporary project files and check localization for the changed dialog strings.
