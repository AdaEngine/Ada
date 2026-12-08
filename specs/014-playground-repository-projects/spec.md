# Feature Specification: Playground Repository Projects

**Feature Branch**: `codex/playground-repository-projects` (proposed)

**Created**: 2026-12-08

**Status**: Draft

**Input**: Open and run a project directly from a repository in Playground, switch branches, and create a pull request in the browser. Keep the project out of Ada Cloud storage.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Open and run a repository project (Priority: P1)

A creator pastes a GitHub repository URL into **Open from repository**, selects a branch and, where needed, the project folder. They can also follow an **Open in Playground** link placed in a repository README. They see the scene, scripts and compatible assets, then press **Run** and play in the browser. A public repository can be opened without signing in to GitHub while the provider allows anonymous reads. A private repository requires authorized GitHub access. Opening and running require no local Studio process.

**Why this priority.** A repository becomes a usable entry point to Playground, including when the creator is on another computer.

**Independent test.** Open a public sample containing a playable AdaScript scene and an asset on the default branch. Confirm the editor and game use the selected revision.

1. **Given** a supported project at the repository root, **when** a creator pastes its URL and opens the default branch, **then** the title, branch, project files and Play are available.
2. **Given** a private repository with a supported project in a subfolder, **when** an authorized creator selects that folder, **then** its scene opens and its relative asset references resolve.
3. **Given** an inaccessible or incompatible project, **when** the creator attempts to open it, **then** Playground gives an actionable explanation and retains any previously open project.
4. **Given** an **Open in Playground** link for a branch and project folder, **when** a creator follows it, **then** Playground opens that project after any required authorization, with Play ready for explicit launch.

### User Story 2 - Switch branches and keep work (Priority: P1)

A creator tries two versions of the same game and returns to their earlier uncommitted changes. They can also create a work branch from the revision currently open.

**Why this priority.** Experimenting in a different branch should take one selection and preserve work in progress.

**Independent test.** Change a scene on one branch, switch to another branch with a visibly different scene, then switch back and recover the original edit.

1. **Given** a dirty branch, **when** the creator switches to an existing branch, **then** the first branch's changes are saved in that browser before switching, and the second branch opens with its own changes.
2. **Given** an open revision, **when** a writer creates a new branch, **then** it points to that revision and opens in Playground. The user can choose to carry their current draft onto the new branch.
3. **Given** a failed download or browser draft save, **when** the creator switches branches, **then** the current editor and its changes remain available.

### User Story 3 - Commit and open a draft pull request (Priority: P1)

A writer reviews the changed files, commits them to a selected branch, and opens a draft PR against the default or another selected branch. A writer can also open a PR for a branch whose changes are already committed.

**Why this priority.** Work done in Playground returns to the same review workflow as work done in desktop Studio.

**Independent test.** Edit a scene in a branch, commit the diff, create a draft PR and confirm the exact diff, author, base and head on GitHub.

1. **Given** authorized write access and a dirty branch, **when** the creator confirms a commit, **then** GitHub records one commit containing the reviewed changes on that branch. When they confirm a draft PR, Playground shows its link and number.
2. **Given** an already committed branch ahead of the selected base, **when** the creator enters a title and submits, **then** the draft PR includes the committed changes.
3. **Given** a branch that moved upstream or a pull request that was already created, **when** the writer retries, **then** Playground keeps the draft or finds the existing PR and shows the next available action.

### Edge Cases

- Branch names may contain slashes. The picker preserves the complete name. A branch removed or renamed upstream is reported without clearing its browser draft.
- If an upstream change makes the draft's base stale, the editor preserves both versions for inspection and lets the user reopen the draft or place it on a new branch from its original revision when that revision is available. Automatic merge is outside this release.
- A creator who edits a public repository before connecting to GitHub can explicitly continue the current browser draft after sign-in. Drafts tied to a private repository remain scoped to the authorized identity.
- Permission denial, expired authorization, rate limits, unsupported files and network failures have separate error states. A read-only session can browse, play and use a local draft.
- Git LFS pointers, symlinks, submodules, native-only build entry points and over-limit required assets are reported as unsupported when needed by the selected project. Unrelated repository files remain outside the editable project.
- GitHub branch rules continue to apply. A rejected commit preserves browser changes and can be retried on an allowed branch. Lost responses are reconciled before retry. A PR failure after a successful commit leaves the commit visible and retryable as a PR.
- If two tabs edit the same branch, stale browser writes cannot silently replace the other draft. A branch change during Play returns to the editor and loads the newly selected scene only after the switch succeeds.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Playground MUST expose **Open from repository** on **My projects**, accept a GitHub repository URL, offer a branch selection, and let the user specify a project folder for repositories with a nested project. It MUST support opening from a Playground link carrying the same input and preserve that input across authorization.
- **FR-002**: Playground MUST read every file for an opened project from one resolved commit, load compatible files into the existing editor, and run supported scenes with the existing browser Player.
- **FR-003**: The repository workspace MUST show its repository, active branch, change status, and access level. It MUST support opening and switching visible branches and creating a branch when permitted.
- **FR-004**: The editor MUST store uncommitted changes in the current browser, keyed by authorized identity where applicable, repository, project folder and branch. It MUST retain the base revision, restore the draft on return after reauthorization when needed, and keep it when persistence, switching or publication fails. Users MUST be able to discard their local draft explicitly.
- **FR-005**: An authorized writer MUST be able to review the selected project's additions, modifications and deletions, enter a commit message, and commit explicitly. The commit MUST affect only reviewed project files, MUST leave unrelated files intact and MUST fail safely when the branch head differs from the reviewed revision.
- **FR-006**: An authorized writer MUST be able to choose a different base branch, enter a title and optional description, and explicitly open a draft PR from a committed head branch in the same repository. The default base MUST be the repository default branch. The editor MUST show the resulting or already open PR and keep any remaining local edits visible.
- **FR-007**: Opening, editing, playing, saving drafts, committing and opening a PR MUST keep repository contents, paths of changed project files, drafts, diffs, previews, asset bytes and PR text out of Ada Cloud requests, persistence and telemetry. GitHub receives the data required by provider operations. Ada Cloud may perform the GitHub authorization exchange, which carries authorization data only.
- **FR-008**: Repository projects MUST keep the existing scene and asset views where supported, use existing project bounds and safe path rules, account for write permissions and preserve the isolated Player boundary. Labels, field errors and status messages MUST work in English and Russian.
- **FR-009**: The repository workspace MUST prevent conflicting simultaneous writes from replacing local work or issuing duplicate publication. Failed actions MUST retain a recoverable draft or a link to the confirmed remote result.

### Key Entities

- **Repository provider** — supplies repository identity, available branches and revisions, file contents and supported write operations.
- **Repository workspace** — an open project at a provider, repository, folder, branch and base revision with a known access level.
- **Branch draft** — editable changes tied to a repository workspace and base revision. It lives in this browser until committed or discarded.
- **Pull request** — a provider review between a committed source branch and the selected destination branch.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A browser user can open and run one public root project and one authorized private nested project with a visible asset, without starting desktop Studio. A README link opens the requested fixture branch and folder.
- **SC-002**: Switching between two branches with different scenes and returning after a reload restores all uncommitted fixture edits on the first branch, while the second shows its own scene and draft.
- **SC-003**: A complete edit, commit and PR exercise produces exactly one commit and one draft PR on the selected branches, with the expected changed paths and unchanged unrelated fixtures. An already committed branch can open a PR separately.
- **SC-004**: A trace of the open, switch, edit, Play, commit and PR actions shows zero project-content requests to Ada Cloud. Storage records and server logs contain none of the fixture's distinct markers.
- **SC-005**: Tests cover rejected branch writes, an upstream head move, lost commit or PR responses, denied authorization, storage failure and simultaneous browser edits without losing the fixture drafts.
- **SC-006**: At a normal desktop width and a narrow touch width, the opening dialog, branch picker and commit or PR forms support the primary flow with visible focus, correct labels and no clipping in English or Russian.

## Assumptions

- GitHub.com is the first provider. Private repository access requires the GitHub App to be made available to that repository and authorization from a user with the necessary GitHub access. Public browsing can fall back to requesting sign-in if an anonymous quota is reached.
- The supported files and runtime are those of a portable AdaScript scene project. Commit and PR creation are available for writable branches in that repository. Fork-based PRs, Lore, GitHub Enterprise Server, native SwiftPM builds, large external asset retrieval, PR merges and live collaboration are outside this first release.
- Existing Cloud project workspaces continue to use their existing entry point and persistence. Repository mode has distinct draft and publishing controls. Cloud AI and Cloud publishing are outside repository mode for this release because those features require their own project-data contract.

## AdaEngine Design

### Ownership and provider boundary

The browser workspace in `Editor/WebUI` owns editor state, routing, branch drafts and Source Control UI. Share snapshot decoding, scene operations, document transactions and the Player bridge with the existing workspace. Supply repository-specific project loading and persistence outside the Cloud workspace controller. Reuse the portable manifest, path and format validation. Keep repository link parameters in the URL fragment for client-side parsing and keep the authorization return target free of repository parameters. Use browser storage for draft changes. The Player receives the current portable project files through its existing isolated bridge.

Use an internal provider contract for repository metadata, branch listing and creation, pinned file reads, commit creation and pull-request lookup and creation. Keep capabilities and errors provider-specific where they affect the UI. Implement one GitHub adapter with browser requests to the fixed provider origin. Resolve a branch to a commit before reading its tree and files, bound reads to the selected project, and reject partial trees unless the full selected subtree can be resolved through bounded follow-up reads. Normalize provider paths through the existing portable validation policy.

GitHub supports cross-origin API calls. Use a user-authorized GitHub App with access to selected repositories. The Ada Cloud authorization endpoint performs the authorization-code exchange and receives no project input. Bind the exchange to the initiating browser with OAuth state and PKCE. Use a short-lived access token kept in the editor process memory, require reauthorization when needed, and keep the token out of persistent browser state, URL history, project snapshots and the Player. Request repository contents and pull-request permissions for the workflows in this spec. Account for the user's existing GitHub access and branch rules.

Use an atomic multi-file commit with the expected branch head as a precondition. Treat commit and PR as two explicit actions. After an uncertain response, verify the remote result using the requested branch and file changes or the PR head/base pair before allowing a retry.

The existing Cloud workspace snapshots and a server-side repository checkout were considered. Browser-to-provider requests meet the content boundary directly and need no workspace or build worker in Ada Cloud. The tradeoff is that branches and PRs follow provider permissions and this browser holds uncommitted changes.

### Interaction proposal

[Rendered proposal](proposal.png), revision 1 (`SHA-256 316b743e791837851bb2139ce11c9d0f41f2f5eddf9760fa93ef5cc9bacf86db`). The proposal shows **My projects → Open from repository**, the in-editor branch picker next to the repository name, and a draft PR form after a commit. Use existing Playground tokens, buttons, input surfaces and modal behavior. Keep the compact editor hierarchy of an IDE branch control, with a persistent selected branch and an explicit repository draft status. The narrow example stacks the form fields, keeps visible labels, and gives touch controls room. In implementation, cover dismiss/focus return, long branch names, loading, read-only, save failures and provider rejection. This is a layout proposal for approval.

### User documentation and evidence

Update [Ada Studio Web](../../Editor/Documentation/StudioWeb.md) for Playground users and link its repository section from [Editor Guide](../../Editor/Documentation/EditorGuide.md). Explain access setup, supported portable projects, branches and local drafts, the exact commit and PR flow, troubleshooting, and what the browser sends to GitHub and Ada Cloud.

The guide example opens a small public AdaScript fixture from a README link, creates a branch in a writable copy, changes the position of a scene object, switches branches and back, commits, then opens a draft PR. Verify that example against production browser entry points on an authorized fixture repository. Run the existing browser tests, build and localization checks, user guide link checks, and offline documentation generator and verification. Inspect rendered desktop and narrow browser states and capture the browser request trace used for the privacy check.

### References

- [GitHub REST cross-origin requests](https://docs.github.com/en/rest/using-the-rest-api/using-cors-and-jsonp-to-make-cross-origin-requests)
- [GitHub App user authorization](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app)
- [GitHub commit mutation](https://docs.github.com/en/graphql/reference/commits)
- [GitHub pull requests API](https://docs.github.com/en/rest/pulls/pulls#create-a-pull-request)
