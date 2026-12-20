# Ada3D tasks

## Foundation

- [x] T001 Record prerequisites, model identity and limitations in Ada3D/research/baseline.md, Ada3D/.gitignore, Ada3D/requirements.txt and Ada3D/README.md. Keep ADRs 0034 and 0035 aligned with the spec.
- [x] T002 Record behavioral Red on actual CLI fixtures in Ada3D/test_ada3d.py. Repeat after each tested slice for Green and Refactor.

## US1 — Local export

- [x] T003 [US1] Add local inference in Ada3D/inference.py, constrained geometry export in Ada3D/mesh.py and run reporting in Ada3D/ada3d.py. Test missing inputs, invalid geometry, cancellation, budget and preservation.
- [x] T004 [US1] Exercise a real chest through GPU inference, Khronos validation, native import and Play. Verify dimensions and appearance in two views.

## US2 — Paired benchmark

- [x] T005 [US2] Author Ada3D/benchmark/cases.csv and Ada3D/benchmark/README.md. Test and implement matching and timing summaries in Ada3D/ada3d.py.

## US3 — Data audit

- [x] T006 [US3] Define Ada3D/data/catalog.csv and Ada3D/data/README.md. Test and implement eligibility, duplicates and leakage in Ada3D/ada3d.py.

## Delivery

- [x] T007 Write Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAda3D.md and link from Sources/AdaEngine/AdaEngine.docc/AdaEngine.md. Check example, navigation, DocC build and independent reproduction.
- [ ] T008 Run convergence, required validation and independent Ada review including guide and outstanding checks, then verify Done.
