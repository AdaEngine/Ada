# Remove the Valley of Winds card from Playground

**Created** 2026-12-16

**Status** Draft for approval

## User Scenarios & Testing

### Create a project in Playground

1. A signed-in user opens **Create**. The page shows **3D Starter**,
   **2D game**, and **Upload project** in their existing section. The
   **Example projects** heading and **Valley of winds** card are absent.
2. A user opens a previously saved Valley of Winds project from **My projects**.
   The editor loads the saved scene and files.

The removal applies at both narrow and desktop widths and in English and
Russian. Keyboard navigation follows the remaining controls.

## Requirements

### Functional Requirements

- **FR-001.** Remove the Valley of Winds card and its single-card section
  from the Playground Create page.
- **FR-002.** Keep both starter cards and the existing upload action available.
- **FR-003.** Keep saved projects, the sample scene data, and existing project
  import and open behavior available.

## Success Criteria

### Measurable Outcomes

- **SC-001.** The Create page has zero Valley of Winds cards, zero Example projects
  headings, and two starter cards in both languages and both layout widths.
- **SC-002.** Both starter cards still open the appropriate kind of project.
- **SC-003.** An existing Valley of Winds project opens from My projects.

## Assumptions

- The screenshot identifies the Playground Create page and the one sample card.
- The requested scope is the card and the heading for its section.

## AdaEngine Design

The [Browser 3D starter design](../../Documentation/Designs/browser-3d-starter.md)
currently specifies a separate Valley of Winds card. Update that design after
approval. The Playground Create page owns the visible change. The project
storage and scene formats stay compatible.

[The annotated visual proposal](proposal/index.html)
marks the section to remove. The page ends after the existing starter cards.

Update the Playground entry-point section of the [Ada Studio Web guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md).
Keep it discoverable through its existing Studio Web links. Verify the starter
example, the offline catalog, and the guide links in the same change.
