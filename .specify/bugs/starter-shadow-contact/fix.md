# Directional shadow contact

- **Slug**: starter-shadow-contact
- **Assessment**: ./assessment.md
- **Result**: applied

## Root cause

A normalized depth bias intended to prevent surfaces from shadowing themselves also affected the noncasting starter floor. With the larger cascade depth span, even the lowest part of a boot could fail the shadow comparison on the floor.

## Changes

VisibleMesh3DLists packs disabled, casting receiver and receive-only as 0, 1 and 2 in the existing shadow flag. The directional cascade shader skips the self-shadow bias only in the third case. The caster pass, distance, filter, local lights, models and saved projects are unchanged. Updated the corresponding source fingerprint. Extended the real WASM distance test with the starter model, two independent contact probes and portable fixture startup on Windows.

## Validation

See [verification](test.md) for before and after results. The previous local player is preserved in .build-tools/064-player-before-contact.
