# Ada DocC Theme

The documentation shares Ada's editorial visual system: solid graphite surfaces, thin gray separators, square controls, bold sans-serif headings, monospace metadata, and blue links and focus indicators. DocC's Dark and automatic dark appearances match the website; its Light choice uses a coherent light monochrome palette. Syntax colors remain distinct in both appearances.

The DocC archive is themed after generation so the source documentation stays compatible with standard DocC tooling. The docs workflow applies this command before search preparation and deployment:

```sh
node scripts/apply-docc-theme.mjs docs
```

The command copies `theme.css` and `theme.js` into the archive and injects them into every generated HTML entry point. It is idempotent and preserves an optional DocC hosting base path. CSS covers API references, articles, navigation and filter controls, declarations, code and tables, plus tutorial overviews, chapters, steps, code previews, assessments, and next-tutorial surfaces. DocC retains its routing, search, responsive navigation, appearance selector, and semantic alert/status colors.

AdaScript code fences use the Markdown language identifier `ada`. DocC keeps this as `data-syntax="ada"`; the unchanged theme runtime adds keyword, annotation, type, string, number, punctuation, and nested-comment highlighting after initial load and client-side navigation.

For visual verification without compiling Swift, use a temporary local copy or GET-only proxy of the deployed documentation and substitute the source theme assets at `/css/adaengine-theme.css` and `/js/adaengine-docc-theme.js`. Check a module, an article, a symbol declaration, search/filter navigation, a tutorial overview and a tutorial step at desktop and mobile widths, including Light and Dark. A proxy checks the current deployed DocC renderer; a newly generated archive still needs its own verification when the renderer changes.


## Authoring public guides

Write a guide in the owning DocC catalog and curate it under Topics. New Studio articles belong in
`Sources/AdaEngine/AdaEngine.docc/Articles/Studio`. Use `<doc:StudioCLI>` inside the same catalog and
[short links](https://docs.adaengine.org/adaengine/studiocli/) from outside. Keep source code, examples
and downloads linked to their original locations. The old Markdown paths contain short pointers for bookmarks.

The keys in `guides.json` identify legacy paths or new DocC source files. Each entry declares a topic
or a reason for keeping a repository document internal. For bundled Studio articles, preserve the
`offline` ID and its position. Regenerate both the offline guide snapshot and the web recipe resource.

```sh
python3 Editor/scripts/update-offline-documentation.py
python3 Editor/scripts/update-offline-documentation.py --check
python3 scripts/check-docc-guides.py
node --test scripts/test-docc-editions.mjs scripts/tests/*docc*.mjs
```

## Publish, backfill and recover

Deploy Docs builds main, develop, release branches and semantic version tags. Run it on main with
the manual input `refs/tags/v1.1.0` to backfill that tag using its own Swift package and guides.
Use the full ref for a branch, for example `refs/heads/release/1.1`. Build main first when migrating
the single-edition site. Backfill releases individually. Only completed publications appear in the picker.

Use the same unprefixed DocC generation command as the workflow. On a case-sensitive filesystem,
use an existing site checkout (or an empty directory on first publication) and a fresh output directory.

```sh
python3 scripts/check-docc-guides.py archive
node scripts/docc-editions.mjs archive previous next refs/heads/main "$(git rev-parse HEAD)"
python3 -m http.server 4186 --bind 127.0.0.1 --directory next
```

The publisher applies the theme, scopes each renderer and its data, and builds the sitemaps and
`editions.json`. Internally DocC uses `data/documentation`. The browser script maps DocC routes to
short addresses. Old bookmarks and unversioned paths open the newest published stable release,
falling back to main when the release lacks the topic. Branch slashes become `~`, which Git forbids
in refs. Release revisions are immutable. Rebuilding the same commit refreshes the theme.

A failed build leaves the published checkout unchanged. A racing push must rebuild its staging tree
from the latest gh-pages commit. Retry failed jobs with the original ref. For a published regression,
revert the affected publication commit on AdaEngine/adaengine-docs gh-pages, check the manifest and
links, then rebuild the corrected branch. Never remove the version index to recover an individual branch.
