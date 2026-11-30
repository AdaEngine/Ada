# External Asset Library plugin runtime implementation

[Approved design](../Designs/external-asset-library-plugin-runtime.md)

1. Extend Studio Tools with a versioned controller interface for detached data. Verify that
   a script receives structured input and returns bounded output through the production VM.
   Preserve existing panel and AI handlers and validate the new package declarations.
2. Connect the workbench gallery to a plugin controller. Let the script select records,
   map storefront URLs, and decide what changes to persist. Keep model picker, validation,
   import, rendering, and scoped file operations in the host. Make the AI actions consume
   the same plugin-owned rules via read-only input and the existing grant.
3. Install updates for managed packages with rollback on failure. Preserve compatible
   versions and listing identity through the upgrade. Use a fixture ZIP and verify that
   replacing the script changes the gallery and AI search in the same Studio build.
4. Update the standalone plugin sources, package builder, and README, and verify the ZIP.
   Document the workflow in the Editor Guide and Studio Tools offline guides. Run targeted
   Swift runtime, installer, upgrade, gallery and AI tests, native acceptance, and independent
   review before publishing and handing off.
