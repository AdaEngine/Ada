# Implementation Plan: Playground workflows in native Ada AI chat

The approved specification owns the four workflows. The hosted Ada AI service will recognize bounded, structured application data alongside native A2UI without adding function definitions to the server tool contract. Only the host constructs actionable chat records. The shared transcript renders those records and routes requests to the desktop or mobile host.

## Architecture and sequencing

1. Reuse the native streamed A2UI protocol and ownership checks. Document native interview guidance in the hosted request. Capture application workflow fences from completed replies so their envelopes do not render as Markdown and invalid or interrupted data cannot produce an action. Preserve native ACP and non-Ada mobile behavior.
2. Persist typed goal, playtest and Store proposals as transcript events, binding proposal actions to the originating project, session, agent and saved state. Approval consumes the current goal revision before sending a normal Build request. Keep the existing composer draft and authorization path. Display verified status only from host outcomes.
3. Reuse the native Play entry points. Persist manual observations and attach them to the owning card. On desktop route supported bounded requests through the scenario runner and evaluate named snapshot assertions against observed values. On unavailable runtimes retain manual Play and label unverified results.
4. Send role search queries through the native public catalog client. Display verified references in native host cards and keep selections and notes with the card. Resolve selected listings again at confirmation. Download supported asset bundles into staging, report real file outcomes, and commit the staged directory only while the project, record and selection are current. Preserve project bundles and plugin install in their existing flows.
5. Compose shared cards and content-measured action rows with native AdaUI controls. Use the existing transcript reader for a current-goal jump. Keep the desktop sidebar and workspace, and put mobile mode, input and navigation in separate bounds using Studio regular glass. Preserve attached files, voice and permissions through existing services. Verify English/Russian, 44 pt iOS and 48 dp Android controls, safe areas, reduced transparency where available, and focus/disabled/selected/approval/error states.

## Verification and documentation

Record behavioral Red/Green/Refactor for the streaming parser, goal approval, playtest evidence and Store transaction. Use focused Editor Swift Testing suites followed by the contributor runner. Exercise a saved project through the native chat and record screenshots in Windows desktop and the relevant Apple/Android runtimes. Report unavailable devices and provider accounts explicitly.

Update the existing Studio Agent Interface, A2UI and Mobile Agent Tools DocC articles and verify their linked topics and generated offline catalog. Use the approved laboratory example to check the workflow through a fixture hosted response and a real native Play session. Run localization and offline documentation verification, record final visual evidence and request independent review.
