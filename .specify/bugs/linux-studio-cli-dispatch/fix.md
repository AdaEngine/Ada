# Guard the Studio project-command dispatcher on Linux

- **Status**: applied
- **Assessment**: [Linux Studio CLI dispatch does not compile](assessment.md)

The workspace dispatcher now references the project-command handler only on macOS and Windows. An unsupported request returns a platform-specific error on Linux. The existing dispatch for supported desktop commands and the Linux cinematic workspace commands remain available.

Contributor CI exercises `EditorCLIProjectCommandTests` when the shared workspace dispatcher changes. The signed native worker workflow continues to build and exercise the Linux package.
