# Short documentation links and version selection

**033-docc-versions** · Improvement · 2026-12-15 · Supplement to 032

Readers need a short shareable address and a clear way to read a guide for the branch or release they actually use. The supplied Swift Package Index screenshot is the reference for the compact version selector.

## User Scenarios & Testing

### US1 — Share a guide (P1)

Open `https://docs.adaengine.org/adaengine/studiocli/` on a fresh browser. Follow an article link, copy the address and reload. The same article opens. An existing bookmark containing `/documentation/` reaches that article with its section preserved.

### US2 — Change version (P1)

See the active branch or tag in the documentation header. Open the selector, identify the latest stable release and choose another entry. Stay on the same topic when present. If the destination lacks the topic, see an explanation and reach that edition's documentation home. Back returns to the previous edition.

### US3 — Publish without losing history (P1)

Publishing a branch revision replaces that branch alone. Publishing a tag retains other tags and branches. A failed or superseded build leaves the last successful documentation available.

### Edge Cases

Cover tags such as v1.9.0 and v1.10.0, prereleases, slash-containing branches, missing data, old deep links, browser history, symbols containing punctuation, tutorial pages and direct visits without a stored preference.

## Requirements

### Functional Requirements

- **FR-001** Remove the public `/documentation/` segment for modules, guides and API symbols. Keep tutorial routes, queries and fragments. Existing addresses stay usable. The website, search results, sitemap, navigation and canonical links use the public form.
- **FR-002** Serve the latest stable release at the domain root. Serve main at `/branches/main/` and use it as the default until a stable build exists. New guides absent from the default edition must link to their available branch. Provide independently addressable releases at `/versions/v1.1.0/…` and other branches at `/branches/develop/…`. Publishing uses main, develop, release branches and semantic version tags. Allow manual builds for a specific trusted branch or tag, including backfilling existing releases. Encode branch names without collisions.
- **FR-003** Display the active edition, branches, release tags and a distinct latest stable label in the existing Ada documentation theme. List successful builds only. Use semantic ordering and keep prereleases distinct. Support a narrow viewport, keyboard, touch and both appearances.
- **FR-004** Switching, browsing, searching and reloading preserve the chosen edition. Missing pages have an explicit fallback. A missing version index must not prevent reading a guide.
- **FR-005** Isolate each edition's data and assets. Preserve successful releases and the last working branch on failed builds. Keep credentials away from documentation builds and pull requests. Never publish from a pull request or treat an unbuilt version as published.

### Key Entities

An edition identifies a built source revision, branch or release tag and its public base address. A topic path identifies the corresponding article independently of the edition.

## Success Criteria

### Measurable Outcomes

- **SC-001** A direct visit, reload, search and browser history work for a guide, a symbol and a tutorial. Old and new CLI URLs reach the same topic where available. No new reader-facing documentation links contain the redundant prefix.
- **SC-002** With two branches and two tags, all four editions remain readable after a branch rebuild. The current edition and newest stable release are correctly identified. Missing topics and unavailable metadata have tested fallbacks.
- **SC-003** Verify the selector at desktop and mobile widths, in light and dark mode, with pointer and keyboard. Validate generated files and isolation locally. Report live deployment separately.

## Assumptions

The existing domain and hosting remain in place. Historical editions reflect their real source revision. The user explicitly selected the latest stable release as the unversioned default on 2026-12-15. No live deployment is requested.

## AdaEngine Design

This supplements the published URL and delivery contract in 032. The AdaEngine documentation build owns routing, version history and the selector. The website consumes the clean links. Existing Studio offline identifiers are unaffected. A plain redirect to a long URL would leave the prefix visible. Sharing one overwritten output across releases would misrepresent older APIs.

Explain version selection and sharing in the DocC guide index, linked from AdaEngine Topics. Document the publishing and recovery procedure in the existing DocC theme guide. Exercise the CLI topic on main and a release, including a release that predates the guide.
