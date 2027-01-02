# Ada Studio Visual Design Rules

Apply these rules to Ada Studio/editor interfaces on desktop, web, and iOS, including
dialogs, settings, inspectors, toolbars, onboarding, and reusable controls. They describe
required design behavior; verify existing controls rather than assuming they already comply.
Game-authored UI follows its own art direction unless the task explicitly adopts Studio styling.

### Before changing UI

- Use [adaengine-studio-design](../skills/adaengine-studio-design/SKILL.md) and
  [ui-ux-pro-max](../skills/ui-ux-pro-max/SKILL.md) for Studio visual/interaction work.
  Use the engineering skills below when the task also changes implementation behavior.
- Inspect the affected screen, neighboring controls, existing theme tokens, and target platform.
  Shared editor UI is AdaUI; do not infer SwiftUI support from Swift syntax or introduce a web
  styling framework into the native editor. Reuse the owning platform's existing components.
- **Present a visual proposal before production UI implementation**: a rendered mockup,
  annotated screenshot, or runnable preview showing layout, controls, spacing, and key states.
  For a small visual fix, an annotated crop of the affected control is enough.
  Reuse an already approved visual when it covers the change; seek approval for a new visual
  direction through the existing feature/design workflow. A prose-only plan is not a visual.
- Use **IntelliJ IDEA, Android Studio, Zed, and Godot** as references for a focused editor:
  compact consistent controls, clear panel hierarchy, readable typography, restrained accents,
  and predictable navigation. Preserve Ada Studio's identity and existing theme tokens.
  Avoid decorative marketing layouts in working editor panels.

### Controls and visual consistency

- **Buttons:** show a themed background or visible border, with distinct hover feedback on
  pointer devices. Toolbar/icon buttons may have a quiet resting surface but must reveal a
  background or border on hover and keyboard focus. Provide pressed, focused, disabled, and
  selected states where applicable; a persistent selected state must survive mouse exit.
  Use real button semantics, not clickable text or a generic container.
- **Dropdowns:** when an interaction calls for a dropdown, use the shared `DropDown`/select
  control or the owning platform's equivalent. Show the current value and disclosure affordance;
  support opening, selection, dismissal, focus return, keyboard navigation, and scrolling long lists.
  Use a combo box only when text entry/search is part of the requirement.
- **Text fields:** use the application theme, a visible border, dark input surface, readable
  text/placeholder, and a **white text insertion caret in Studio's dark theme**. Show focus and
  validation errors without changing layout. Provide labels rather than placeholder-only names.
  If a supported alternate theme changes these colors, use its corresponding contrast-safe tokens.
- **Boolean settings:** prefer a `Toggle` for an immediate on/off setting. Use checkboxes for
  multi-selection or deferred form choices, segmented controls/radio buttons for mutually
  exclusive modes, and buttons for commands. Choose by meaning and available space.
- **Icons:** prefer **Material Icons / Material Symbols**, using the existing bundled font or
  asset helper. Keep size, weight, optical alignment, and filled/outlined style consistent.
  Do not substitute emoji or arbitrary Unicode glyphs for interface icons. Add localized tooltips
  describing icon actions and shortcuts when available, plus accessible names for icon-only
  controls. Decorative icons beside an explicit label need no duplicate tooltip/name.
- **Theme and layout:** reuse semantic colors, typography, spacing, borders, radii, and shared
  control styles. Add missing reusable roles to the existing theme instead of hardcoding a new
  palette per screen. Keep alignment, control heights, padding, and panel density consistent.
  Support long English/Russian labels, empty/error/loading states, and narrow windows.
- **Fonts and visual direction:** use only Studio's existing font assets and text roles.
  Do not add font files, remote font imports, substitute font families, font-pairing catalogs,
  or alternative visual style/palette catalogs. Build new UI within the existing Studio theme.
  Keep readability, wrapping, glyph coverage, and text-scaling checks for the actual Studio fonts.
- **Accessibility:** provide visible keyboard focus, logical navigation, readable contrast, and
  non-color cues for state. Tooltips supplement labels and accessibility semantics.
  Keep animations subtle and respect reduced-motion preferences.

### iOS and touch

- Design for fingers: at least **44 x 44 pt** tappable areas, including small icons, with enough
  separation to prevent adjacent actions firing accidentally. A larger hit area may surround a
  smaller visual icon; it must not overlap another control's hit area.
- Provide immediate pressed feedback. Essential actions, help, and state must work without hover;
  expose icon meaning through visible labels, accessible names, or a touch-operable help affordance.
- Respect safe areas, the on-screen keyboard, text scaling, orientation, and compact/expanded layouts.
  Adapt desktop density for touch rather than shrinking a desktop toolbar onto a phone.

### Required visual verification

- Inspect the **rendered result** on each affected platform against the approved proposal and
  these rules. Build success, source inspection, and unit tests alone do not prove visual quality.
- Exercise default, hover (pointer), pressed, focus, disabled, selected, open, and error states
  where applicable. Check dropdowns, caret visibility, icon tooltips, keyboard use, and touch targets.
- Check the supported themes, narrow/normal layouts, scaling, English/Russian text, and relevant
  empty/loading/error content. Confirm no clipping, overlaps, invisible borders, or focus loss.
- Include screenshots/preview paths and a brief compliance result in the handoff. Name the
  platforms and states actually checked; report unavailable runtime/device checks as blocked.
  Fix discrepancies before declaring the UI complete. Include this evidence in independent review.
