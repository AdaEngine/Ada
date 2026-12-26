# Implementation plan

The browser presentation uses the existing chat message and event store. Attach activity to the user turn at the point where tools are actually invoked. Keep the provider conversation intact. Use compact private summaries in the timeline and keep operation times separate from waits.

The existing plan tool may publish a revision-bound proposal. The plan card records a user-approved revision and starts a Build turn through the normal permission path. The local Python host supervises two bounded parallel proposal requests under its existing Sloppy operation. It sends bounded results over the parent stream. The browser validates scope and merges compatible file and scene proposals for a single authoring transaction. The Sloppy parent handles the final tool call. Use sequential Build on providers without this capability.

Extend the existing A2UI Store choice, verified catalog data and project apply staging. Connect the guided play card to the existing Play controller and scenario runner. Keep camera controls and overlays in the editor presentation. Add a bundled design interview skill and document these controls in Studio Web and its offline snapshot.

Validate behavior through the local agent, scene authoring, import and Play suites. Render the running, waiting and completed states through the approved Studio layouts. Use an independent reviewer after validation.
