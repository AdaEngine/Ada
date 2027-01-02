# Hardware candidate and fallback checks

- **Result**: verified

The original classifier at d490a2c75 reproduced six failed expectations with the new test-facing enumeration. The fixed classifier passed all three traversal and motion tests twice. The single-sided Vulkan scene differed from the software reference by 0.0004901, within the existing 0.005 limit. Mixed, masked, distance-limited, reflected and singular placements retain candidate filtering. Restoring a positive scale re-enables hardware culling.

The initial focused Windows run passed 90 tests and skipped six. Of 551 registered checks in the first wider run, 518 passed, 32 were skipped and one exposed a race in the hardware capture helper. A cold Vulkan driver was still preparing the hardware pipeline after 24 frames, so the test compared a fallback frame. Only the test now allows another capture while the pipeline is explicitly preparing, bounded by a five-second deadline. Errors, backend selection and the image threshold are still checked.

In four alternating runs per configuration at 1440 × 810 with matching ray and filter budgets, changing only the renderer increased median FPS from 253.7 to 273.0 in Pica Pica and from 341.0 to 355.5 in Many Lights. The companion SAGA change raised the joint medians to 299.3 and 371.6. The Vulkan counters showed the same draw, index, dispatch and submission counts as the preceding renderer.

Both fixed poses without the radiance cache matched byte for byte. With the cache enabled Many Lights matched, while 510 of 1,166,400 Pica Pica pixels differed by more than three channel levels relative to d490a2c75. The mean absolute channel error was 0.0281 on the 0–255 scale. The full cross-platform contributor matrix remains outstanding.
