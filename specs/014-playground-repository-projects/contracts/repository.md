# Repository Interfaces

The browser opens `/projects#repo=<github HTTPS URL>&branch=<name>&folder=<relative path>` or uses the library form. Omitted branch means repository default; omitted folder means repository root.

The GitHub provider resolves metadata, branch choices, pinned commit and project files. Expected-head commit and PR lookup/create return GitHub identity metadata. Client-facing errors distinguish access, stale revisions, unsupported projects and retryable transport failures.

Ada Cloud exchanges an OAuth code through `POST /v1/auth/github/repository/exchange`. The request accepts code and PKCE verifier only. A second same-origin endpoint returns public GitHub App connection configuration. Bind the browser to the OAuth popup with origin and state. No project fields travel to either endpoint.
