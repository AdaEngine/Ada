# Ada Studio CLI implementation plan

[Approved scope](../Designs/studio-cli-releases-and-editor-commands.md).

Deliver one public command surface. Keep existing aliases and JSON behavior stable.

- Register new verbs through the existing desktop parser and launcher. Exercise argument
  handling and the executable process against temporary projects.
- Share the Android deployment, project test, project store, documentation, and Studio
  Tool services. Verify artifact reuse, both project runners, and local data round trips.
- Share authenticated workspace discovery and handlers across direct terminal calls and
  AdaMCP. Verify live commands and stdio handshake with an actual running workspace.
- Make the installed and standalone launchers expose the same GitHub release installer.
  Verify release selection, checksum, extraction, coexistence, and startup on a clean host.
- Keep client registration and skill management scoped to the selected client. Verify
  idempotence, preservation of existing settings, and safe removal with isolated homes.
- Resolve Ada Cloud and analytics service requirements. Exercise available account and
  consent behavior and identify any service or credentials required for end-to-end checks.
- Update the discoverable Studio CLI guide, verify documented examples, and use the
  shared validation runner and independent review for the final evidence.
