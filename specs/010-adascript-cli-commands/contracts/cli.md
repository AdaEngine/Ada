# CLI Contract — Project Commands

- `adastudio command` shows built-ins and adds project groups for the current open workspace when available.
- `adastudio command <group>` displays the corresponding declaration metadata.
- `adastudio command <group> <name> --message "Hello Ada"` passes required named inputs.
- `--project` overrides current directory resolution. `--format json` uses the existing JSON report with the detached result.
- Runtime errors and argument failures use the existing nonzero exit contract.
