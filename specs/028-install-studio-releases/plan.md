# Implementation plan — desktop release installation

[Approved specification](spec.md) · 028-install-studio-releases

## Summary

Supply a small, independent installer executable for each POSIX host. Use the same binary for first installation and from the bundled CLI. Keep the Windows launcher and non-install dispatch intact. The Build with Ada prompt describes installation for all three platforms in English and Russian, including releases that lack a standalone installer.

## Technical context and ownership

- Editor/scripts/studio-install owns selection, transfer, validation and publication. Go 1.26 builds a single executable without Swift or a runtime install. Use the standard library for HTTP, ZIP, tar, hashing and binary inspection. Pin golang.org/x/sys for the platform no-replace rename primitives. Stream through bounded readers and private staging.
- Linux packaging and the macOS standalone lane stage the helper and create the separate asset and digest. Preserve bundled CLI and user PATH dispatch, including the internal CLI marker. Preserve macOS nested signing and notarization. Update Swift CLI help and diagnostics.
- GitHub Actions attach Linux x86_64 and aarch64 CLI binaries and their digests on release publication. The existing macOS website lane can upload its Developer ID signed and notarized CLI, app archive, and digests to an existing GitHub release from the signing Mac.
- The Studio CLI DocC article covers installation and verification. Update platform references and Documentation/Designs/studio-cli-releases-and-editor-commands.md. Verify navigation, offline guide relevance, native examples and the Windows regression suite.

## Constitution check

Approved spec hash starts with 2e6dbc3b. No renderer or Studio UI changes. Register exact paths, run Red before code and Green/Refactor against the same behavior. Use real packaged commands on each available host, report unavailable environments, and require independent review. Preserve concurrent unrelated edits.

## Validation

Test the launcher with a temporary distribution and controlled HTTP responses, real archives, executable headers, checksum failures, exact tags, pagination, wrong CPUs, unsafe paths, link chains, cancellation, limits and simultaneous installs. Cross-build both architectures on both OSes. Validate published archives and sample commands per [quickstart](quickstart.md). Native signing, runtime and clean-host checks cannot be inferred from cross-builds.
