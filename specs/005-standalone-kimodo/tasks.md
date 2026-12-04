# Tasks

- [x] T001 Verify platform compatibility, signed native worker staging, previous-contract rejection and safe updates. Launch a second provider fixture directly on each host. [FR-002, FR-005, FR-006, FR-008, SC-001]
- [ ] T002 Enable Linux tool registration, Plugins placement, installation and the shared native job lifecycle. Test cancellation, process trees, staleness and project isolation. [FR-003, FR-004, FR-005, FR-008, SC-003]
- [ ] T003 Build separate Windows and Linux plugin archives and validate locks, launchers, CUDA diagnostics, authentication and shared retargeting. [FR-001, FR-006, FR-007, SC-004]
- [x] T004 Update Animation Authoring, Studio Tools, Editor Guide navigation, offline catalog and the external plugin README. [FR-003, FR-006, FR-007]
- [ ] T005 Validate fresh RTX 4070 inference and portable clip playback. Validate staged native Linux, rendered locales and layouts, and contributions. Complete convergence and independent review. [SC-001, SC-002, SC-003, SC-004, SC-005]

## Runtime evidence

Both native ZIPs were built and locally signed. Windows Studio validated the real package panel and exercised a second provider's signed native executable, portable clip result and process-tree cancellation. Windows PyTorch 2.8.0 with CUDA 12.8 executed on the RTX 4070, and the worker retargeted the public NVIDIA sample to 12 editable tracks over five seconds. The production generation request returned `modelAccessRequired`. Fresh text-conditioned inference still requires the user's authorized Hugging Face session.

Ubuntu under WSL passed all 12 Linux Studio extension tests, including installing the Linux ZIP, mounting its panel and running the independent Linux executable through Studio's native process API. Linux Python loaded the packaged Kimodo extension module. The Windows panel was rendered in English and Russian at normal and compact widths. A rendered standalone Linux session and the complete contribution gate remain pending.
