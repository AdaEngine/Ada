# Publish Ada Studio and engine guides in DocC

**032-unify-docc-guides** · Improvement · 2026-12-15 · Draft for approval

Creators should be able to follow a link from Build with Ada, browse the same guide on the documentation site and read it in Studio when offline. An author should need to correct an instruction in just one place.

## User Scenarios & Testing

### US1 — Follow a guide from the website (P1)

1. Open Build with Ada in English or Russian and follow the CLI guide. The link opens the Ada Studio CLI article on docs.adaengine.org. The installation instructions include release selection, platform limits, verification and an example JSON result.
2. Follow the links to Studio Tools and multiplayer in the release article. The guide and requested section open directly. Download and source example links still reach their original assets.

### US2 — Browse by task (P1)

Open the AdaEngine documentation home. Find the Studio guide, then navigate to creating a project, using agents, building, exporting or debugging. Readers can distinguish editing terrain in Studio from programming terrain with the engine. A search for either topic returns a meaningful title and summary.

### US3 — Read a saved guide offline (P1)

Open an existing Studio reference to the CLI, animation authoring or terrain with the network disconnected. It resolves to the same guide as before. Follow an internal link to a bundled guide. A change to the canonical source appears in both editions after regeneration.

### Edge Cases

Cover old bookmarks, same-name articles, duplicated sections, heading anchors, case-sensitive paths, image and sample references, old release limitations, unsupported features and modules currently omitted from publication. Preserve locally edited instructions, including the Linux and macOS installer changes.

## Requirements

### Functional Requirements

- **FR-001** Account for every guide under `Documentation/` and `Editor/Documentation/`. Move maintained user material into DocC, merge overlapping instructions, and retain separate articles when the tasks differ. Record the original path and final destination or an explicit reason for keeping a document internal. Include relevant user instructions embedded in public READMEs and examples, including Android, meshlet preparation and AdaPlayer preview.
- **FR-002** Publish navigable groups for Studio, agents and tools, build and deployment, engine features, scripting and development. Keep the existing API reference URLs. Include the AdaNavigation and AdaMultiplayer catalogs in the published site.
- **FR-003** Give each public guide one authoritative source. Keep all working examples, supported platform notes, meaningful images, internal links and section targets. Check outdated claims against current behavior. Keep the distinction between released and upcoming capabilities.
- **FR-004** Replace reader-facing GitHub Markdown links in the website, articles, release notes, public READMEs and guides with documentation site links. Use native cross-references within DocC. Preserve direct links to code, release downloads, examples, repositories, issues, licenses and change history where those are the actual destination. Retain a short pointer at previously shared Markdown URLs on main, including the CLI guide. Historical commit URLs cannot be redirected.
- **FR-005** Preserve every existing offline article identifier, section and working cross-reference. Keep the offline set curated. Support local tooling, tests and agent references that currently read moved paths. Regenerate the bundled snapshot from the same sources. Preserve both desktop and browser instructions for AdaScript gameplay recipes, including the browser agent's packaged resource and tested code blocks.
- **FR-006** Future contributor guidance directs new public guides to DocC. Automated checks identify uncurated articles, duplicate identities, broken links and new public links to GitHub copies of guides. A failed check identifies the source and broken destination.

### Key Entities

An article has an authored source, a published route, a navigation entry and, when bundled, a stable offline identity. A former Markdown location may point readers to its replacement without retaining a second editable copy.

## Success Criteria

### Measurable Outcomes

- **SC-001** All 82 top-level Markdown files in the two documentation folders and relevant nested guides have a recorded disposition. Every migrated guide is reachable through Topics and has a generated page with search metadata. No new broken references, duplicate articles or missing referenced assets.
- **SC-002** The English and Russian Build pages and public articles point to generated documentation pages. Zero links to GitHub-hosted copies of migrated guides remain on those surfaces. Check the CLI install section, Studio Tools, multiplayer schemas, navigation and both terrain pages explicitly.
- **SC-003** All 62 existing offline identities still resolve, including `CLI`, `EditorTerrain` and `Terrain`. Offline regeneration, navigation tests and the snapshot consistency check pass. Browser and desktop recipe examples still match their respective tools. A second generation yields no differences.
- **SC-004** Verify the combined documentation build, search preparation, website build and localization tests. Exercise the CLI example against a supporting launcher and verify its documented output. Report any unavailable platform or deployment checks independently.

## Assumptions

The published language remains English. Localized website navigation keeps its current labels. The existing documentation domain, theme and deployment process stay in use. The change prepares both repositories for release. Production publishing and rewriting published history are outside this request.

## AdaEngine Design

**Ownership.** The AdaEngine repository owns the articles, offline catalog, author guidance and publication checks. The ada-website repository owns public entry points, localized routes, articles and generated site outputs. The documentation site must serve the new URLs before a production website rollout. Validate destinations against generated pages first.

**Article and navigation.** Use the existing AdaEngine catalog for the Studio guide under `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/`. Curate it from `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. The CLI guide is `StudioCLI.md`, with the intended canonical URL `https://docs.adaengine.org/documentation/adaengine/studiocli/`. Verify the emitted URL and install section anchor. Include `adastudio install latest --format json` and links to the platform requirements. Use the owning module catalog for module-specific guides.

**Scope by audience.** Include practical workflows for desktop, mobile, Playground, agents, scripting, assets, UI, animation, rendering, audio, physics, tooling and profiling. Separate Studio and runtime material for A2UI, Spine, Movie Maker, terrain and animation. Reuse an existing guide where an old file is already a pointer. Preserve publicly cited benchmark evidence as a dated, contextualized reference.

**Compatibility.** Keep the 24 Studio, 26 engine and 12 AdaScript offline references working. In particular, retain `EditorAnimationAuthoring` and `EditorTerrain` independently of the runtime articles. Keep the existing website translations, static pages and agent prompts consistent with the new links. Source-oriented links in contributor material can stay relative.

**Internal material.** Keep design decisions, specifications, agent maintenance instructions, release operations, handoffs, audits, raw measurement logs and test reports in the repository. Extract any unique public instructions from mixed documents. Project and sample files stay runnable at their current locations.

**Alternatives.** Copying whole Markdown trees into the published output would leave navigation and offline readers dependent on separate copies. Moving only the CLI would leave other public links unresolved. Authoring once in DocC addresses both problems.
