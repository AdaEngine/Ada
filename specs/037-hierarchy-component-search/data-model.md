# Hierarchy search data

- **Component choice** has a stable, fully qualified scene key, an authoring label and searchable labels. The distinct choices are derived from the open scene. Duplicate authoring labels expose the qualified key.
- **Search criteria** consist of trimmed text and an optional exact type. An exact choice persists through edits to its type within the document and resets when the document changes.
- **Visible hierarchy row** retains the existing entity identity and tree fields. Its result state distinguishes direct matches from context ancestors. A component-only text hit carries the matched display label.
