# Verification — Prefab Tabs and Entity Colors

- On Windows, the behavioral Red reproduced loss of hierarchy color through the normal YAML and JSON scene serializers. Green and Refactor passed both fixtures.
- The focused Windows editor run passed six tests. It covered ordinary versus prefab rows, separate action hit targets, missing and malformed references, split-pane tab activation, preserving a dirty tab after a save conflict, instance-local colors, save/reopen, Undo/Redo, and the previous hierarchy selection and drag case.
- A complete Windows QA bundle opened a fixture. The prefab action opened Player.ascn alongside Playground.ascn. After switching back, the Entity Color menu set Playground Floor to Green and the saved scene contained the color token. Both 220 pt and narrow hierarchy presentations showed separate prefab and visibility actions. The narrow screenshot has the inspector open and text truncation leaves the row actions visible.
- Screenshot: `studio-prefab-hierarchy-windows.png` in the task visualization directory. The status bar reports the fixture's enclosing checkout. The QA editor was built from the feature's main checkout.
- The documentation check verified 60 bundled guides. All seven new English/Russian pairs have matching placeholders. The strict localization check reports duplicate Session keys present in main before this work.
- Apple and Android rendered checks are unavailable on this Windows host. The full contributor gate and independent completion approval remain pending.
