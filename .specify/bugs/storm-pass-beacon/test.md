# Bug Verification: Storm Pass beacon direction

- **Slug**: storm-pass-beacon
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

BeaconTests.beaconOnlyInFront renders both directions in the live flight path at 640x360 using SAGA Vulkan on Windows with ADAENGINE_GOLDEN_SAGA=1. The central red minus blue difference looking away fell from 162 to 13. Looking back still shows the amber lamp. The same test failed before repair, passed after repair and passed after sharing the chassis transform. Native images are in .build-tools/storm-pass/beacon-red and beacon-refactor. The full renderer suite is tracked separately.
