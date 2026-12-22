# Play Toolbar Alignment

- **Result**: in-contract
- Severity: low
- Source: User screenshot of Mesh Terrain Workshop in Playground on 2026-12-08.

## Observed and expected behavior

Press **Run** with the scene objects panel visible. The bottom toolbar sits left of the center of the game while the game badge aligns with the full viewport. The toolbar should align with the horizontal midpoint of the running game, including when the console is open. The editor keeps its existing panel-aware tool placement.

## Cause and fix

The preview inherits the editor's horizontal sidebar offset from the base stylesheet. The stage itself uses the full viewport. Scope a centering and width override to the Play workspace. Verify the actual rendered stage and toolbar boxes in Edge at 1370 and 390 CSS pixels, with the console open and closed. Confirm both separately queried settings buttons open the same dialog.
