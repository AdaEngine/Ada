# Playground loses the game brief, drops tool results and stalls the editor

- **Slug** playground-agent-context
- **Created** 2026-12-26
- **Source** Creator report in the project conversation
- **Verdict** Valid
- **Severity** High. A valid sequence of reads can interrupt a paid authoring turn before the first playable edit.
- **Result**: in-contract

## Report and expected behavior

The creator asks for usable games, correct replies, fewer interruptions, lower token use and a responsive window without sacrificing quality. The existing [browser autonomy requirements](../../../Editor/Documentation/AgentAutonomy.md) require the agent to author, repair and verify games from a brief. [Game creation](../../../specs/046-playground-one-shot-3d/spec.md), [testing](../../../specs/068-playground-autonomous-testing/spec.md), [activity](../../../specs/069-playground-agent-activity/spec.md) and [turn length](../../../specs/071-playground-agent-turn-length/spec.md) require current evidence, complete call pairs, a responsive editor and respect for per-request limits.

## Reproduction on ebb6bc12b

1. Run the browser loop against deterministic hosted responses using the bundled workflows, a selected game UI workflow and the grouped web schema. Read the API, then read the same 68,000-byte source twice in one round. The next request is 207,936 bytes even before Cloud converts it. The two tool results and schemas alone occupy over 157 KB. The 49 KB guidance brings the provider payload above the 190,000-byte Studio limit. The actual user message disappeared. Only a 4,000-character prefix of its text survives in guidance. Bigger batches can silently drop every new tool result.
2. Switch from a vision conversation to text-only Ada AI. Saved frames and user images still enter the request, which the provider rejects. Each round includes an unfiltered workflow directory of 107 descriptions. Grouped progress accepts steps only, yet guidance asks for a flat action with unsupported plan fields.
3. Inspect the ordinary 3D check. An empty diagnostics list and a frame count as playable without observing controls. The loop marks returned failures as successful activity, and a failed build or unavailable test can escape the plan failure check. Old runtime feedback can be sent beside current results.
4. Populate a 2D project with 320 more entities. Four consecutive Studio scene reads took a median 682 ms in a Node 24 fixture. Each hierarchy row asks for the scene again during a streamed response. Every read decodes the files and parses YAML. Appending chat also serializes all previous tool output, and a completed scene edit can prepare the same viewport twice.

## Root cause and proposed remediation

Confidence is high for the local reproductions. Live provider rates and billing are unmeasured.

- In `Editor/WebUI/src/agent.js` and an adjacent context helper, account for the actual schemas, instructions and serialized UTF-8 data. Retain the full current request, selected workflows, relevant decisions, errors and latest call pairs. Remove redundant payloads, make large results explicit and recoverable, and keep the catalog available on demand. Honor provider vision, current validation and the existing per-request and saved-project limits.
- Match prompts to advertised actions. In `agent.js` and `quest.js` distinguish saved changes, build, observed input effects, incomplete checks and failed verification. Keep the existing approval, Store, one-repair, Stop and Undo boundaries. Check interruption, cancellation and repeated work through the actual browser loop.
- In `studio.js`, `documents.js`, `scene-codec.js` and the relevant browser helpers, avoid repeated decoding and validation of unchanged data during agent activity. Keep mutable edit copies isolated, invalidate on project or scene changes and preserve native integer precision, YAML and collaboration.
- Cover these cases in focused WebUI tests, then run the owning suite, build, localization, synthetic request measurements and a browser Player gameplay check. Use only synthetic projects and local provider fixtures. Keep saved work, provider limits, authorization, renderer quality, visual design and public schemas unchanged.
