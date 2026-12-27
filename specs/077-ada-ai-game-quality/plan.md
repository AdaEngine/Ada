# Implementation plan for English game quality checks

## Summary

Keep game controls separate from the 32 fresh trials. Use the existing Play tools for product checks. An offline command prepares prompts, validates observation records and compares paired results. It has no provider connection.

## Technical context and project structure

- The browser agent in `Editor/WebUI/src/{agent,quest,creation}.js` negotiates the scenario capability. For fresh supported recipes verify one observable effect and reset on an isolated Player. Keep existing input checks for older hosts. A targeted repair uses the same scenario. Preserve ordinary authoring, permission checks, text-only output and Stop.
- Desktop Ada AI in `Editor/Sources/AdaEditor/Agent/EditorCloudAgentService.swift` gives scoped Build instructions when the scenario binding exists. The shared game-builder skill explains how to select a meaningful interaction from a request, compare a near miss, inspect live fields and try a second round. No new tool schema or UI.
- `Editor/WebUI/scripts/game-quality.mjs` is a local Node command using built-in libraries. The evaluator privately prepares two unfamiliar English prompts and reads the six original English fields. Humans or authorized drivers record real outcomes against individual revisions. Compare each platform, preserve incompleteness, ties, actual failures, repeated pairs and ratings. See [the record contract](contracts/evaluation.md).

## Constitution check

Revision e73415d5 was approved in chat. The design supports implementation without editor controls or new services. Keep fixtures and scores out of generation. Use task-owned caches and no funded inference without an explicit budget. A changed design needs renewed review. These constraints hold after planning.

## AdaEngine validation

Use the task's registered paths and TDD records. Focus on `node --test Editor/WebUI/test/quest-verification.test.mjs Editor/WebUI/test/game-quality.test.mjs` and Swift Testing in `Editor/Tests/AdaEditorTests/EditorCloudAgentTests.swift`. Rebuild the native contract from its actual sources if required. Run WebUI tests, localization, build, browser Play and Windows Studio scenario checks. Verify controls including injected faults with the same inputs. Keep missing prerequisites visible.

Update `Editor/Documentation/AgentAutonomy.md`, the browser and agent-tools references and the StudioCloudAI and StudioWeb DocC sources. Keep AdaEngine Topics and offline guide IDs. Run the firefly check, offline generator and check, guide links and applicable documentation build. Run contribution review, check convergence and request an independent review covering the final scope, reports and outstanding human tests.
