# Publish Ada guides through DocC

## Context

The public documentation at docs.adaengine.org is generated from Swift DocC catalogs. The repository's Documentation and Editor/Documentation directories contain public guides alongside contributor procedures, architectural decisions, and records of validation work. Release readers should be able to open the corresponding public guide directly from a feature tile.

## User scenarios

1. A release reader selects Read more and lands on the named feature in the documentation, including when opening a deep link directly.
2. A contributor updates a published guide in one source file and can build the hosted documentation and the applicable Studio offline materials from that source.
3. A contributor following an existing repository link can still find the intended guide after it joins the catalog.

## Requirements

- **FR-001**: Make the public guides in Documentation discoverable in DocC, organized by user task. Include relevant editor guides needed by the release page.
- **FR-002**: Keep one canonical text for each guide. Preserve repository links and Studio offline consumers during migration.
- **FR-003**: Keep contributor workflow records, plans, historical performance reports, and architecture decisions in their current repository navigation. Curate the public catalog by audience.
- **FR-004**: Use stable DocC URLs for release tiles, with specific topics or heading links where available. Validate generated pages and section identifiers before integrating them with the public release page.
- **FR-005**: Keep publication under the existing release and documentation workflows. Provide a locally served static DocC build for review before publication.

## Proposed approach

Inventory public-facing guides and their existing consumers. Move the canonical guides into the owning DocC catalog in batches, with repository redirects or link updates as appropriate. Reuse existing articles when topics already have canonical DocC pages. Use the release guide as a topical index and a direct destination where focused documentation is needed. Retain the existing combined DocC workflow and offline index generator.

An alternative is to stage Markdown from its current source paths into a temporary catalog at build time. That preserves repository paths but adds link rewriting and asset staging to the build. Prefer explicit moves and updated consumers unless the inventory shows they cannot preserve a required path.

## User documentation and evidence

Index the 1.1 release guides in the AdaEngine catalog landing page. Verify the generated release guide and each migrated article, title, relative asset, and route. Run the existing offline documentation check for any moved guide consumed by Studio. Validate representative links from the release page in a local browser.

## Success criteria

- The release page opens the corresponding DocC documentation for each featured topic.
- The hosted build can discover the selected guides from AdaEngine Topics.
- Source links and applicable offline guides resolve after migration.
- Release-site and documentation publication occur only with separate authorization.
