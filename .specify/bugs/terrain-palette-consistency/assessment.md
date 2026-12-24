# Terrain palette inconsistency

## Reproduction and expected behavior
Select an editable source terrain in desktop Studio, open the placement tool from the inspector, and switch to Textures. The generic brush accepts any supported model, including beams and bricks. Its name must reflect this. The same compact toolbar, active paint mode and preview row should remain usable when changing palettes.

## Findings
The two screenshots show a misleading plant-specific label and an abrupt layout change. The dock uses the compact palette only for Mesh Instancing. Materials falls through to the older sculpt column with unstyled commands, large wrapping text and no empty state. This breaks the approved compact palette layout and Studio control rules. Severity is moderate, affecting discoverability and access in a shallow dock.

## Repair and validation
Reuse the 063 palette and brush layout for material layers. Keep the existing terrain operations, resource identifiers and manifest format. Use neutral labels in both languages and the inspector. Test a mounted switch, empty palette, selection, erase, sizing and return to meshes. Inspect the desktop build with a working copy of Storm Pass.

- **Result**: in-contract
