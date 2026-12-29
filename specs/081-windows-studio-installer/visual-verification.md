# Visual acceptance checks for the installer proposal

Evidence covers six static PNGs. Chromium rendered the standard 1040 × 610 window in Russian and the 460 × 620 compact window in English. All renders passed a check for document overflow, content bounds, loaded images, loaded Studio fonts, and browser console errors. The review below applies to the concept.

## Hard Gate

| Rule | Status | Evidence |
|---|---|---|
| R-02 | PASS | Rendered copy contains no em dashes. |
| R-03 | PASS | All labels, actions, and file information fit within the panel in the six renders. The compact view fits within its viewport and shows 44 px action targets. This is a Windows setup window. |
| R-17 | PASS | Release numbers are the existing 1.1.0 and 1.2.0 example. The mock progress has no numeric claim. |
| R-18 | PASS | No testimonials are shown. |
| R-23 | PASS | The title icon, astronaut and stickers are existing project assets. The composition uses the requested scattered game artwork. |
| R-24 | PASS | The design has no navigation links. |
| R-25 | PASS | Measured label contrast is 5.20:1 or better, including text on the panel, field, secondary action and primary action. Warning and success labels exceed 9:1. The illustrated focus outline is 7.93:1 against the panel. |
| R-26 | PASS for static proposal | Each illustrated action has a defined destination in the spec. The PNGs contain no active controls. |
| R-27 | PASS for static proposal | First install covers the empty local state, staging covers busy, and the locked-file screen shows a recoverable error. |
| R-28 | PASS | No FAQ is shown. |
| R-32 | PASS for static proposal | The retry render shows the intended focus ring. The native keyboard path is a specified acceptance check. |
| R-33 | PASS | The staging and editor source are untouched. The mock was authored as a separate document. |
| R-34 | PASS for static proposal | The existing Studio dark theme is shown. Native system high contrast is a specified acceptance check. |
| R-35 | PASS for static proposal | Chromium rendered and checked all six images. Labels were checked against the action descriptions below. A PNG has no click-through. |
| R-36 | PASS | No security, compliance, or performance claims appear. |
| R-37 | PASS | Studio theme and the requested playful composition were established before rendering. |
| R-38 | PASS | The icon, artwork, package versions, and example DLL are from existing project material or the observed update error. |
| R-39 | PASS for static proposal | The illustrations and glyphs are decorative. Screen stages have explicit labels. Native accessible names, input states, and status announcements are specified for implementation. |
| R-40 | PASS for static proposal | The existing images have explicit dimensions and reserve stable space. No external scripts, fonts or field performance claims are present. |

### Illustrated actions inspected

- **Choose…** opens the Windows folder picker and returns the selected destination to the first-install screen.
- **Install** validates a fresh destination and starts staging. **Update** preflights the existing installation and either starts staging or shows the waiting state.
- **Check again** repeats the process and file check. The active installation remains in place while Setup is waiting.
- **Cancel** exits before any changes, or cleans up temporary staging before the final switch. The window close action follows the same rules.
- **Open Studio** launches the installed editor after a successful update. **Close** dismisses the completion screen.

## Purpose-Gate

| Rule | Status | Evidence |
|---|---|---|
| R-01 | PASS | Studio blue identifies actions and progress. Amber and green reinforce written status. |
| R-04 | PASS | Existing Material warning, desktop, success and close glyphs describe their adjacent content or window action. |
| R-06 | PASS | Cal Sans carries Studio's existing title voice, Open Sans carries the interface, and JetBrains Mono separates file details. |
| R-07 | PASS | Flat Studio surfaces leave room around the scattered art. |
| R-08 | PASS | Actions use simple labels without decorative arrows. |
| R-09 | PASS | The version and state appear as plain text where they inform the task. |
| R-10 | PASS | The work panel stays opaque for readability. |
| R-12 | PASS | One shallow panel shadow separates the task from the decorative layer. |
| R-13 | PASS | No decorative glow is used. |
| R-14 | PASS | One task panel holds the complete installation state. |
| R-19 | PASS for static proposal | Artwork stays still. The only proposed motion communicates a real change in progress. |
| R-22 | PASS | The stickers use Ada Playground's existing single-player illustration, with source linked in the design. |

## Liveliness

| Check | Status | Evidence |
|---|---|---|
| Dials and direction | PASS | Energy 3 / Rhythm 3 / Motion 1 was declared before rendering. |
| Consistency | PASS | Artwork varies in scale and position, while the interaction area stays stable. |
| Focal point | PASS | Each state has one main title and one primary decision. |
| Structural whitespace | PASS | Margins keep artwork outside the controls and group the folder and action row. |
| Accent | PASS | One blue action accent anchors the panel. Semantic waiting and success colors appear only when needed. |
| Identity motif | PASS | The Playground astronaut and its surrounding pieces tie the setup to Ada's game-authoring product. |
| Design Read | PASS | A playful gaming-tool setup within Ada Studio's existing visual language was established before generation. |

## Craftsmanship & Quality Locks

| Check | Status | Evidence |
|---|---|---|
| Intentionality | PASS | The design explains each visual choice in the English spec. |
| Functional completeness | PASS for static proposal | Action semantics are mapped above. Native execution is outside the PNG deliverable. |
| Content-driven composition | PASS | The panel content follows versions, destination, work state, recovery, and completion. |
| Resilience | PASS for static proposal | Both tested widths fit. The compact version reduces peripheral art first. |
| Evidence over claims | PASS | Versions, icons and game artwork have known sources. |
| R-05 | PASS | The setup is a desktop window with an asymmetric art composition and one work area across states. |
| R-11 | PASS | The window, panel and controls use separate 12 px, 10 px and 6 px radii. |
| R-15 | PASS | Install, Update, Check again and Open Studio name the next actions. |
| R-16 | PASS | Copy describes the next task and current state. |
| R-20 | PASS | Ada's existing Playground imagery gives the installer a recognizable product association. |
| R-21 | PASS for static proposal | The available Studio desktop palette informs the dark mock. Windows high contrast is included in the native design requirements. |
| R-29 | PASS | The controls use Studio neutrals and one primary accent. Illustration colors stay in the decorative layer. |
| R-30 | PASS | The visual borrows Studio's own settings conventions and Playground illustrations. |
| R-31 | PASS | Palette, typography, artwork, spacing, layout and motion each have one-line rationale in the spec. |

Native installation, input, accessibility, high contrast, and rollback must be exercised after implementation. The Chromium screenshots establish the rendered concept only.
