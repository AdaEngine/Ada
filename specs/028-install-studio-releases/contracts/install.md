# Installer boundary

Both entry points accept the syntax and output in [FR-001 and FR-006](../spec.md). The portable executable handles only install and help. Existing Studio commands stay in the editor. The helper receives install as the first argument. Only the installer contacts GitHub. The package builder emits one named launcher and SHA-256 per platform. Preserve native signing before checksumming.
