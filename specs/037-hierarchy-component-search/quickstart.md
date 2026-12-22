# Verify hierarchy component search

Open a scene in a complete staged Studio distribution. Create a collapsed parent with `Flags` carrying Sprite and `South Wall` carrying an authored decal. Add `Sprite Notes` without Sprite, an object with Sprite Animator alone, and a disabled entity using a project component.

1. Search for `sprite`. Check the component label beside the match and select `Flags` to open its Inspector. Select Sprite in Components to see only exact hits and their parents.
2. Switch between English and Russian. Search for the displayed Sprite label and the Russian singular term for decal. Select `South Wall` and verify the Decals section.
3. Use the keyboard to open, narrow, navigate, select and dismiss the picker. Check focus return, independent clearing and an unmatched search. Verify the app's hover, pressed, disabled and selected visuals at standard and narrow widths.
4. Remove the last active type instance, undo, redo, and switch scenes. Check the empty state, recovered results and saved expansion. Repeat touch actions in the mobile and spatial layouts where devices are available.
5. Run the focused `EditorInspectorGroupTests`, the Studio localization check, the DocC guide check and the offline documentation generator check. Keep actual editor screenshots with the validation evidence.
