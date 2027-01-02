# Ray-query preparation checks

- **Result**: verified

The moving room revisited all seven parts on the previous renderer. The regression test moves a lamp and a solid object and compares transforms, emitter words, identities and motion history with a fresh scene. It also checks that the original shading textures remain in use.

An additional stationary scene has two explicit instances. It changes emission, emitter collection, atlas size, proxies and membership. Two review cases reproduced stale data. One kept only one of two parts when a graph overlay was removed. The other accepted a 128-pixel atlas after a failed read at 256 pixels followed by a retry with the previous texture set.

All four regressions passed in the green and refactor runs. The six targeted tests passed. The wider ray tracing run passed 88 tests and skipped six. The Windows Vulkan rendering run passed 517 and skipped 32 in 89 suites. The groups overlap. Other platforms and Direct3D 12 were not tested.

Release, Ryzen 9 7900X, RTX 4070, Windows 11, Vulkan Immediate, 1440 × 810. Both builds use the same SAGA revision, the same instance uploads and the same portable denoiser. The isolated scene marker records even calls under 50 microseconds. The median of 400 samples per version fell from 0.8747 to 0.1714 ms on moving Pica Pica and from 0.62295 to 0.0086 ms on Many Lights. In separate paired runs without timers, median FPS changed by +0.65% and −0.17% respectively. The window preparation step spent longer waiting for a free backbuffer. These observations support lower CPU preparation cost without establishing a frame rate improvement from this change alone.

The Vulkan command and geometry counters matched the preceding revision. Both stationary Many Lights images and Pica Pica with the world-space cache disabled were byte-identical to that revision. With the cache enabled, 629 of 1,166,400 Pica Pica pixels differed by more than three channel levels. The moving fixture reached identical robot positions and light counts at both tested steps. Its image differences are reported separately from the stationary comparison.
