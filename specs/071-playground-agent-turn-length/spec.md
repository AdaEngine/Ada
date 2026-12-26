# Feature Specification for Playground Agent Turn Length

- **Work item** 071-playground-agent-turn-length
- **Created** 2026-12-25
- **Type** Improvement
- **Status** Draft for approval

## User Scenarios & Testing

### User Story 1 - Complete a long Playground request (P1)

A creator asks Ada to work on a project. The run can continue past 40 model requests and complete in the same conversation with its existing tool history and saved edits.

**Independent test.** Use a fixture provider to return one successful tool action per request for more than 40 requests, then return a final answer. Verify the answer, tool receipts, reported usage, and completed turn. Run this through both the local Swift worker path and the browser-owned model loop.

1. Given the first 40 model requests returned tools whose results were received, the next request can use the current history and continue the same run.
2. Given the user presses Stop after request 40, the turn cancels and the last committed edit remains available.
3. Given the provider reports a usage limit or the session loses authorization after request 40, the run stops with the applicable outcome and prior work stays available.

### Edge Cases

- A browser disconnect, a stalled request, or an unexpected worker exit can end a run at any step.
- A tool can fail more than once. The existing loop detection and tool permissions continue to govern repeated and unauthorized actions.
- The browser owns one streaming request when the Swift worker owns model iteration. This remains one run even when the worker makes many upstream requests.

## Requirements

### Functional Requirements

- **FR-001.** A Playground turn has no fixed ceiling on the number of model requests or tool rounds accumulated across the turn. This applies to the local ChatGPT Plan worker and to providers using the browser-owned loop, including the local fallback.
- **FR-002.** Existing Stop, conversation and project switching, authorization, duplicate-action handling, provider limits, timeouts, and payload and context budgets remain effective at their current boundaries. The number of completed requests does not change turn admission, billing mode, or tool permissions.
- **FR-003.** A run completing after 40 requests uses the standard completed state and usage accounting. A run interrupted after 40 requests reports its observed outcome through the existing presentation.
- **FR-004.** Fixture scenarios terminate explicitly after a known number of responses. The finite sequence belongs to the test fixture.

## Success Criteria

1. The real local Swift worker and browser fallback both process at least 45 model requests with tool receipts and then present the fixture's final answer in one turn.
2. In a separate fixture, Stop after the old ceiling releases the active turn and preserves a committed edit. A rejected or expired session still prevents the next provider request.
3. Playground runtime coverage verifies the ordinary local launcher path without sending live paid model requests.

## Assumptions

- The scope is the accumulation of requests and tool rounds over a Playground turn. A size or item budget for an individual request, response, or saved record is a separate boundary.
- Native Studio harness settings and hosted provider quotas are outside this improvement.
- This change can ship independently of Playground Agent Diagnostics.

## AdaEngine Design

This changes the model-request ceiling specified by [Sloppy agent loop for local Playground](../066-playground-agent-loop/spec.md). Keep the Swift worker authoritative for its model loop. Remove the worker's local step guard and use the pinned Sloppy configuration's `enforceToolRoundLimit` setting. The dev bridge continues checking authorization before each provider request and keeps the request count as a measurement. The browser-owned loop runs until a final reply, cancellation, or error. Its Swift-worker path retains its single-stream contract.

Using a larger numeric ceiling would introduce another deterministic stop and fail the requested behavior. Use the existing Sloppy option without modifying the dependency. Keep the 40-request baseline in the regression fixtures and demonstrate success past it through the real loop entry points.

After approval, update the durable 066 contract and the existing [Develop Ada Studio for the web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWebDevelopment.md) article. Use its existing DocC navigation. Document long-run completion, Stop, recovery, and a fixture that continues beyond the old ceiling. Validate the example, guide links, and relevant browser and WSL paths.
