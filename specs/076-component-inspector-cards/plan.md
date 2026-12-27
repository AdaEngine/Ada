# Implementation plan — Component cards in the scene inspector

**Branch** `codex/component-inspector-cards` · [Approved specification](spec.md)

## Constitution check

The exact specification and visual were approved. Use native AdaUI, the existing theme and Material symbols, focused Swift Testing evidence, a discoverable guide, and an independent reviewer. Work in the isolated branch. The branch includes the pending compact UI Component implementation that supplies the approved layout.

## Implementation boundaries

- Create one desktop card shell for the authoring Inspector. Resolve appearance from the existing registry categories. Keep a neutral fallback for unclassified or reflected components.
- Keep collapse state in the Inspector, preserve header and remove action identifiers, and render the current field editors inside the shell. Keep existing special and grouped fields. Keep touch and Play Mode readers outside the desktop authoring change.
- Use the existing localized remove command hint and accessible button semantics. Reserve the trailing remove control when the title wraps.

## Documentation and validation

Update the Inspector groups guide and refresh the offline catalog. Retain its DocC navigation and exercise the guide's selection and editing steps in Windows Ada Studio. Record a focused failing test, Green, and Refactor, run contributor checks, then obtain independent review. Capture the ordinary and narrow Windows layouts, accept both supported locales, and collect pointer, keyboard, edit, and removal evidence on a test project.
