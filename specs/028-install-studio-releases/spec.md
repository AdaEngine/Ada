# Install Ada Studio releases on Linux and macOS

**Work item** 028-install-studio-releases · Improvement · 2026-12-15 · Draft for approval

**Request** Extend the Windows release installation experience to Linux and macOS. A creator or coding agent should be able to install a complete, compatible Studio release with its engine SDK from the terminal.

## User Scenarios & Testing

### US1 — Install Studio for the first time (P1)

Download the standalone installer launcher for the host from an official release that ships it. Run `./adastudio install latest --format json` without a Studio installation, source checkout, administrator privileges or developer toolchain.

1. On Linux x86_64 the launcher can install the v1.1.0 Linux archive. The returned directory contains runnable `adastudio` and `ada-studio` launchers.
2. On Apple silicon the launcher can install the v1.1.0 macOS application. Its returned path ends in `.app` and includes `Contents/MacOS/adastudio`.
3. With a newer release for a different platform, the same request selects the latest compatible stable release. No project opens and no editor window appears.

### US2 — Install a specific release alongside another (P1)

Use a new installer or the CLI bundled with a supporting Studio version. Run `adastudio install v1.1.0` while a different release is open. The requested release gets its own directory. The running installation and current PATH remain unchanged.

1. A custom `--destination` containing spaces or Unicode is the exact final directory or app path. The result identifies the absolute path and exact tag.
2. An explicit macOS tag such as `editor-v1.0.0-20261013` selects that release only if its app supports the host. A Linux request for that macOS-only tag fails with a clear explanation.
3. Repeating the request with an occupied destination preserves its contents and explains how to select a new path.

### US3 — Recover from an unsuccessful installation (P1)

Interrupt a download or supply a corrupt test archive. The user sees the failing stage and can retry without repairing any installed version. An agent requesting JSON receives a failure result, never a partial success.

### Edge Cases

Cover unsupported hardware, missing or ambiguous assets, malformed tags, incomplete checksums, rate limits, offline hosts, disk exhaustion, interrupted extraction, conflicting concurrent installs, broken links and paths outside the destination. A verification failure stops installation. It must never silently select an older version.

## Requirements

### Functional Requirements

- **FR-001** Both new platforms support `adastudio install <latest|release-tag> [--destination <path>] [--format text|json]` through a standalone launcher and the updated bundled CLI. Existing Windows behavior and all other commands remain compatible.
- **FR-002** Use official AdaEngine/Ada GitHub releases. For `latest`, browse stable published releases newest first across pages. Skip drafts, prereleases and releases with no eligible archive and matching checksum. An exact tag may select a published prerelease. Never substitute another tag, infer a tag from a version number, or build from source.
- **FR-003** Match the host OS and native architecture. Recognize Linux x86_64 and aarch64 tarballs, macOS arm64 and x86_64 ZIPs, and compatible universal Mac apps when published. Prefer an explicit native build over a universal one. Confirm the payload architecture before success. Skip incompatible legacy apps during latest selection. Reject ambiguous candidates of the same priority.
- **FR-004** Verify the published SHA-256 for the exact archive before unpacking. Restrict downloads to official release assets and their trusted delivery redirects. Bound network waits and extraction resources. Reject traversal, duplicate or colliding paths, special files and escaping links. Preserve executable permissions and internal framework links. Verify the bundled editor, CLI, SDK and platform resources. On macOS require the official signed, notarized standalone app and retain system security checks.
- **FR-005** Default to `~/Applications/Ada Studio <tag>.app` on macOS and `$XDG_DATA_HOME/ada-studio/releases/<tag>` on Linux, using `~/.local/share` when unset or invalid. A custom Mac path must end in `.app`. Reject occupied paths, including dangling links. Resolve relative paths from the caller's directory. Keep incomplete files private and publish the verified installation as one operation without replacing an existing entry. Clean up owned temporary data on handled failures and cancellation.
- **FR-006** Return success only for a complete installation. Text output gives the tag and location. JSON writes one object to stdout with `ok`, `command`, `tag` and `installedPath` on success, or `ok: false`, `command` and an actionable `error` on failure. Keep progress off JSON stdout. Exit with 0 for success, 2 for invalid usage, 4 for installation failure or 130 for handled cancellation.
- **FR-007** Make the first-install launcher available as a separate, host-specific release asset with a checksum and document how to obtain and verify it. The macOS launcher must satisfy native distribution requirements. Existing releases need no changes. Older bundled CLIs retain their original capabilities.

### Key Entities

A release tag identifies one published release. A distribution pairs a platform archive with its checksum. An installation is the complete app or directory selected by its absolute path. The installer launcher can be newer than the target distribution.

## Success Criteria

### Measurable Outcomes

- **SC-001** On a clean Linux x86_64 host and an Apple silicon Mac, both the standalone and bundled entry points install a compatible release using the documented commands. The installed CLI reports its version and validates a sample AdaScript project.
- **SC-002** The supported selection matrix covers tagged and latest requests, mixed platforms, older universal Mac releases, a second results page and an unavailable architecture. Every case returns the expected tag or documented failure.
- **SC-003** Two different versions can coexist where available. In a race for a single destination exactly one installation succeeds. All negative cases leave zero partial installations and preserve existing releases.
- **SC-004** Scripted callers can parse each JSON result without filtering human output. Windows launcher regression checks and documentation examples pass. Record native host evidence separately from archive fixtures.

## Assumptions

An internet connection and standard host facilities are available. Runtime dependencies of the selected Studio release still apply. The verified v1.1.0 asset names are `AdaStudio-1.1.0-x86_64-linux.tar.gz` and `Ada-Studio-1.1.0-20261213-macOS-arm64-notarized.zip`. Older Mac releases use names such as `AdaEngine-1.0.0-20261013-macOS.zip`. Each has a matching `.sha256` file. A tag alone does not guarantee a build for every CPU.

## AdaEngine Design

Extend the [accepted release installation contract](../../Documentation/Designs/studio-cli-releases-and-editor-commands.md) and update that durable design with the approved behavior. Studio owns CLI behavior and help. The desktop packaging and release tools own standalone launchers, distribution integrity and release-facing instructions. A separately downloadable launcher supports first use by an agent on a machine without Studio. A bundled-only command would require a manual first installation.

Keep `ada_tool.py`, application updates, project dependencies and PATH management independent. Exclude automatic version switching, removal, listing, SDK-only installs, Store editions, mobile, website changes and publication of a live release.

For creators and agent authors, update [the CLI guide](../../Editor/Documentation/CLI.md) and [its navigation](../../Editor/README.md). Include first installation, choosing a tag, exact destinations, missing assets, older CLI limitations and how to run the installed command. Verify the links, help, JSON examples and applicable offline guide checks. Exercise `./adastudio install v1.1.0 --format json` on both native hosts using the new launcher, then run the installed CLI's `--version` and `validate` against a sample project.
