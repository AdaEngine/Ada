# Detached directional shadow on the Playground floor

- **Result**: in-contract
- **Severity**: visible rendering defect

A 3D Starter on the local WASM Player shows a conspicuous gap under the planted boots. At 1420 × 800 with the editor camera at [1.12, 1.36, -2.08] rotated by [0.107, -0.246, 0.027, 0.963], compare frames with the sun's shadows on and off. Neither patch of floor beside the soles darkens. Lowering only the receiver comparison bias restores both contacts.

The floor receives shadows but cannot cast them. Flat 3D applies the full normalized depth offset even though the receiver cannot shadow itself. The 96-unit depth range magnifies this offset. Pass the existing cast and receive states through the packed instance flags. Omit the self-shadow bias only for receive-only directional comparisons. Preserve shadow distance, filtering, local lights, disabled receivers and bias on casting objects.

Update VisibleMesh3DLists.swift, flat3d.wesl and the corresponding web contract fingerprint. Extend the WASM shadow distance regression with the starter, portable Windows fixture startup and module MIME handling. Verify both boots, the normal camera, movement, jumping and existing distance checks. No change to saved scenes or assets.
