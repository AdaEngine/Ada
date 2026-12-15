# Tasks — install Studio releases

## Setup and foundations
- [x] T001 Record behavior-first launcher coverage in script/test_studio_release_install.py and Ada TDD evidence.

## US1 — first installation
- [x] T002 [US1] Build the portable command and resolve eligible assets in Editor/scripts/studio-install with pagination and precise errors (FR-001–003, FR-006).
- [x] T003 [US1] Stage both release launchers and digests via script/package_studio_linux.py and Editor/fastlane/Fastfile, preserving signing and CLI forwarding (FR-007).

## US2 — tagged installs
- [x] T004 [US2] Implement tag, destination and checksum behavior and host validation in Editor/scripts/studio-install (FR-002–005).
- [ ] T005 [US2] Verify both entry points and --help, version, sample validation and Windows compatibility (SC-001, SC-004).

## US3 — recovery
- [x] T006 [US3] Test malformed inputs, cancellation, limits, race safety and transactional publication in Editor/scripts/studio-install (FR-004–006, SC-002–003).

## Delivery
- [x] T007 Update Editor/Documentation/CLI.md, Editor/README.md, references and the accepted design. Check examples and links.
- [ ] T008 Run Green, Refactor, native and cross-build checks, convergence, contribution validation and independent review.

Linux x86_64 (Ubuntu on WSL) passed portable latest and tagged installs, bundled
tagged installation in a Unicode path, refusal to replace, version and sample
validation. Both official Mac ZIPs support ARM64. The older universal editor
has an ARM-only SDK compiler and must be rejected on Intel. T005 and
T008 require a Mac for signing, Gatekeeper and actual launch. The manual
Studio release installer workflow covers a live install on Apple silicon.
