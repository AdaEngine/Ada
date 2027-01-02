# Implementation Plan — Ada Studio CLI Setup

## Scope and design

Implement the approved [specification](spec.md) inside AdaEditor. Keep the existing desktop distribution gate and user installer. The notification and General settings page share a desktop tooling service and a single local preference. The service distinguishes discovery, a missing override and an installable bundled launcher. The first workbench mount begins the session check. Notification actions use the existing router, and the settings page uses the existing desktop settings window, themed controls, and file pickers.

## Technical approach

- Resolve the saved path first and otherwise inspect absolute `PATH` entries and persistent per-user locations. Share bundled launcher lookup with the installer. Reuse Windows registry path reading for both discovery and installation.
- Store only the committed path. Validate the draft before committing. Use the existing process runner for the explicit version check with bounded output and a timeout. Associate the result with the current settings draft and saved selection.
- Resolve the session warning after every successful setup. Keep failures visible and route missing bundled launches to the official guide. Use the existing app menu's installer presentation and notifications so all entry points refresh the same state.
- Read and update both language catalogs. Expose keyboard-operable actions and contextual status using the existing Studio controls and notification card.

## Evidence and documentation

Use the native Settings page model for the first Red test and temporary executable files, preferences and notification state for resolver behavior. Check the real CLI version contract, render notification and settings states through staged Studio where host prerequisites allow, and record any unavailable host checks. Update the CLI article, Studio Guide settings link, generated offline catalog, Build and Play reference, and durable CLI design. Run the existing localization, offline, DocC, and contributor checks before independent review.
