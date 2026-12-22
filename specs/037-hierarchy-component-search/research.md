# Implementation decisions

- Read authored component keys. Hierarchy already has the entity graph and component keys. A live ECS query would omit scene-only state and require synchronizing with the renderer or runtime.
- Use one lookup per distinct type for labels within an active query, and use the exact key for selection. This supports unregistered types and avoids decoding payloads or localizing the same type for every entity.
- Reuse AdaUI buttons, text fields, scrolling, focus, and existing Studio styles. The current native `DropDown` forwards a fixed list to a system menu and has no text filtering surface. A searchable select hosted in the hierarchy offers a locally scoped text field and keeps other selectors unchanged.
- Keep the results in authored tree order. A flat hit list would remove the contextual branches users already rely on.
