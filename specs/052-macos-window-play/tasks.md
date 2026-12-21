# Tasks

- [x] T001 FR-001, FR-003. Exercise real channel framing and child exit on macOS, record Red.
- [x] T002 FR-001, FR-002. Share the role, session and native destination. Keep the Windows wrapper.
- [x] T003 FR-003, FR-004. Route Stop, capture, scenarios, reload, language and live inspection. Record Green and refactor.
- [x] T004 SC-001, SC-002. Run staged Release Play, capture, stop, repeat and benchmark Medival with HUD.
- [ ] T005 SC-003. Update StudioDebugging, check navigation and run contribution checks and independent review.

## Validation on macOS

- The staged Release build ran Medival at 2048 × 1400 with the Metal HUD.
  Studio PID 49521 launched player PID 49593, captured the game camera and
  ran a siege with no script errors. Stop ended the child. An earlier staged
  build ran two consecutive sessions in one editor with distinct child PIDs.
- The four consecutive four-second intervals measured 41, 42, 46.25 and 45 FPS.
  Their median was 43.5 FPS, up from 25.375 in the shared-process run with
  the HUD. The 60 FPS target remains open.
- Six channel tests, 45 focused engine tests, four Metal shadow tests and
  two staged process tests passed. The staged tests cover profile samples,
  reload rejection for a missing import, recovery, capture and shutdown.
- The StudioDebugging guide is linked from the AdaEngine DocC catalog.
  Windows, the full CI matrix and interactive toolbar states remain unverified.
