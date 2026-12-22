# AdaScript completion in Web Playground

**Improvement 063** · Extends the approved completion interaction. Reuse [the approved popup](preview.png) in the AdaScript editor, with AdaScript names and signatures. No new visual direction.

## User scenarios and testing

- Type `Math.` and then `cl`. Select `clamp` to insert `Math.clamp()` with the caret between parentheses. Complete `Input.` from its own members. Do not mix unrelated types. Respect an existing argument list.
- Type a prefix of a function or variable defined in the current draft. Offer matching declarations, language keywords, annotations and public API names. Hide private implementation types. Hide the popup inside strings and comments. Dismiss on Escape, cursor movement, read-only changes and file switches.
- Use Ctrl+Space to open suggestions, arrows to select, Enter or Tab to accept, or click or tap an item. One undo restores the prior source, redo re-applies it. Preserve collaboration, existing editing permissions, ordinary indentation and WESL behavior.

## Requirements

- **FR-01.** Provide local completion to writable AdaScript source files in Web Playground. Use the existing exported browser API contract, existing syntax rules and current draft. Match a member immediately after a known receiver dot, or an identifier after two typed characters or an explicit request. Show available signatures, return types and concise help. Omit unknown members. This is lightweight lexical assistance, without full type inference or a remote language service.
- **FR-02.** Share the existing CodeMirror menu and input behavior with WESL. Keep both languages' candidates separate. Preserve native Studio. Skip IME composition. No network or AI request per keystroke. Keep existing project history, selection and shared text transactions intact.
- **FR-03.** Keep English and Russian interactions, narrow layouts and 44 px touch targets. Document shortcuts, a worked example and limitations in [Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md), linked from AdaEngine.md. Refresh the offline catalog and check the shipped example against real API data.

## Success criteria

- **SC-01.** Focused tests cover API lookup, member filtering, draft and annotation matches, ignored contexts, replacement boundaries, existing parentheses and WESL isolation.
- **SC-02.** In an actual Playground project, demonstrate keyboard and touch completion, one-step undo/redo, focus, selection, dismissal, long lists and no stale edits. Check English/Russian desktop and narrow browser layouts. Run affected editor, collaboration, guide and build checks. Record platform gaps and request independent review.
