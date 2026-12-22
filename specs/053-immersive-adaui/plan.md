# Spatial AdaUI implementation plan

## Context and constitution

Use Swift 6.2, Swift Testing, the existing SAGA host and the approved scene contract. Preserve windowed clients, the low-level renderer and the dirty checkout. Register paths and record behavioral failures before fixes. Keep platform dependencies behind the visionOS 26 adapter. No Studio UI changes.

## Flow and boundaries

1. **Interaction** (FR-003/004). Add terminal events and tracking cancellation to AdaSpatial. Test transformed hits, capture exclusivity, interruption and release with real engine inputs. Keep untargeted entities on the existing path.
2. **Content** (FR-002/006). Add AdaUI attachment declarations, document subtree mounting and retained window textures. Reuse the UI draw pipeline and register dirty surfaces by window ID. Verify bindings, scaling and identity across frames.
3. **Host** (FR-001/006). Compose SpatialView in AdaEngine. Register the scene via AdaEngineEmbeddable, route input before picking, render once per frame and project the surfaces into the reverse-depth eye targets. Tear down each session and expose failure recovery.
4. **Game** (FR-005). Adapt the sibling Medival visionOS project to the local package. Use engine models, live document views and AdaScript rules. Remove prototype platform objects. Exercise the approved scenarios on the simulator and separately report hardware limits.
5. **Evidence**. Update the immersive guide, navigation and Medival instructions. Check sample compilation, DocC links, focused and downstream tests and the repository review profile. Record findings from independent review and retest corrections.

## Risk controls

Use the existing host clock and graphics queue. Keep metre-to-point conversion separate from texture density. Bound texture extents. Verify both visible coverage and empty space in mixed mode. Use controlled synthetic poses on simulator only where tracking is unavailable. Reuse existing build caches within disk constraints. No generated site edits.
