# Validation guide

## Automated

```powershell
swift test --package-path Editor --filter EditorTweak
```

## In Studio

1. Open a project with a 3D scene containing point lights named `Torch...`.
2. Add the example file from `Editor/Documentation/Tweaks.md` under `Tweaks/`.
3. Open **Tweaks** in the right tool strip. Drag brightness: all torches change during the drag. Undo once: all revert.
4. Change one torch in the Inspector: the control shows differing values.
5. Rename the torches: the control shows the broken state. Open another scene: the group offers **Open Scene**.
6. Restart Studio: the group is still there.
7. With an agent connected, ask it to add a colour control; the group updates and the tool icon marks new content.
8. Repeat the visual states in English and Russian and at the narrowest panel width.
