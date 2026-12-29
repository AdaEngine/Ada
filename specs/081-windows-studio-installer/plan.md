# Implementation Plan: Ada Studio Windows Installer

## Summary

Build an offline Windows x64 WPF setup executable against the Windows inbox .NET Framework. Embed the existing portable distribution and approved artwork. Keep graphical setup outside the installed editor and reuse the extracted ZIP PowerShell installer for path checks, staging and directory replacement. The GUI checks running Studio instances before extracting and the installation service checks again before the final switch.

## Technical Context

- **Platform** Windows x64, per user, without elevation. Build with the installed Windows .NET Framework compiler and WPF references.
- **Packaging** Compile a standalone window and embed the same ZIP produced by the Windows release packager. Link the setup and checksum into the existing artifact workflow.
- **Safety** Scope checks to the selected installation. Serialize graphical setups per destination, validate the extracted payload, defer cancellation during replacement, and retain rollback recovery. Register the uninstaller per user.
- **Validation** Exercise real Windows processes and temporary distributions. Inspect the built setup against the approved design, run packaging and installation tests, and record independent review.

## Project Structure

- `Editor/Platforms/Windows/Installer/` owns window rendering and orchestration.
- `script/` owns installer core, packaging and Windows integration tests.
- `.github/workflows/studio-windows-release.yml` builds and attaches the setup.
- DocC Studio CLI and Studio Guide document interactive installation.

## Constitution Check

The approved specification covers both user stories and UI states. Test the existing installation path and real running process behavior. Deliver discoverable documentation, review the final diff independently, and record platform results.
