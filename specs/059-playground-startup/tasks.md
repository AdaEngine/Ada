# Playground startup tasks

- [x] T001 Record the actual 3D Starter baseline and runtime environment (FR-05, SC-03).
- [x] T002 Prove failure, fix and recheck cancellation, warm loads, validated progress and fallback with Preview and studio-player.js (FR-02/03, SC-01/02).
- [x] T003 Exercise the export runtime and server before and after bounded reads, stream compilation and gzip negotiation. Check fallback and byte equivalence (FR-04, SC-04).
- [x] T004 Build the approved miniature world and localized accessible stage display in WebUI. Verify both themes supported by this screen, sizes, motion preferences, error and retry (FR-01/02/03, SC-01/02).
- [x] T005 Update StudioWeb.md under AdaEngine.md, regenerate the offline catalog, verify links, walkthrough, WebUI tests and localization.
- [x] T006 Run the matching Player export, repeat the measurements, capture results and use contributor review and independent Ada review (FR-05, SC-03/04).

## Local verification

The Windows in-app browser ran 3D Starter with WebGPU in an 800 × 450 frame against a loopback Python server in Ubuntu WSL, serving the same Windows drive. The baseline was f902c17b8. Each cold run used a fresh URL prefix, followed by a new iframe with the same URLs and normal browser caching. Each series ended with Play and Stop. These are local Preview.load to first usable frame times. They exclude sign-in, project creation and fixture preparation. Cache keys were isolated without resetting the OS file cache. Builds and manual browser checks overlapped some runs.

| Build | Run | First usable frame samples (ms) | Median (ms) |
| --- | --- | --- | ---: |
| Baseline | Cold | 26762, 25303, 24007, 21296, 22666 | 24007 |
| Updated | Cold | 10039, 9722, 9234, 8981, 8979 | 9234 |
| Baseline | Repeat | 23091, 21701, 21298, 31276, 29299 | 23091 |
| Updated | Repeat | 7721, 15286, 7895, 7813, 7825 | 7825 |

Median elapsed time fell 61.5% cold and 66.1% on repeat. Both local targets were met. The following independent phase medians use the receipt times of existing loader milestones instrumented only on the benchmark server. The main thread can deliver several events together after a stall. A zero interval means coincident notifications. The intervals are approximate, overlap work such as streaming compilation and do not sum to the median total.

| Build | Run | Mount | Engine | Graphics | Resources | WASI and instantiation | First frame |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline | Cold | 317 | 778 | 184 | 14097 | 6971 | 606 |
| Updated | Cold | 286 | 311 | 86 | 3396 | 0 | 454 |
| Baseline | Repeat | 307 | 775 | 199 | 14234 | 6539 | 457 |
| Updated | Repeat | 106 | 321 | 61 | 6826 | 0 | 397 |

The 94,236,122-byte module matched the 31,912,949-byte gzip response after decoding. All 314 exported manifest entries and their bytes matched. The final export used the measured loader and player code. The local server on port 8081 returned application/wasm, Content-Encoding gzip and Vary Accept-Encoding.

The bundled starter ran in an isolated Workspace fixture with real player requests. A draft entered during an uncompressed delayed launch survived Play and Stop. A missing resource with a long URL showed the failure panel. Enter retried successfully. The 44px retry action remained visible at 390 × 740. The island and stage text fit the dark scene at desktop and narrow widths in English and Russian. A fixture forcing the reduced-motion CSS confirmed static tiles, stream, window and track while status advanced. No operating-system preference was changed. No physical mobile device, hosted environment or other browser was tested.

The 403 WebUI tests, 10 local server tests, 3 packaging tests, localization, contract, offline documentation and quick contribution checks passed. Independent review confirmed the narrow layout and interaction fixes in source. The full native test suites and full contributor completion gate were outside the requested focused validation.
