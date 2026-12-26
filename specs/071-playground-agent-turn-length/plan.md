# Implementation Plan for Playground Agent Turn Length

## Contract and ownership

Use the approved [specification](spec.md). The Swift Playground host owns local Plan iteration. The Python bridge admits each upstream attempt, revalidates the session, and cleans up the worker. The browser owns iteration for other Playground transports and the local fallback. Its worker-backed path owns the request and browser tool callbacks for one server stream.

## Changes

1. Replace the Swift bridge's round guard and counter with the pinned Sloppy loop configured with its tool round limit disabled. Retain the output budget, lifecycle, and duplicate action handling.
2. Remove the Python bridge's attempt ceiling. Keep the attempt count used to recognize a completed model run. Revalidate authorization for each request and its permitted recovery.
3. Keep the browser loop running until it receives a final reply, encounters an error, or is stopped. Keep the worker path at one stream and preserve the error mapping for older worker versions.
4. Update the 066 contract and the Studio Web development guide. Keep the existing DocC navigation and provide a fixture invocation for a long run.

## Evidence

- Capture a behavioral Red for the existing Swift binary and the browser fallback. Green and Refactor use the same test entry points with an isolated rebuilt Swift binary and the current WebUI source.
- Exercise long completion, cancellation after the old ceiling, session expiry on a retry, tool receipts, and usage. Scope to the real worker and browser run entry points using deterministic transports.
- Run the Python Plan bridge and WebUI tests, localization and production bundle build. Validate the documentation example in WSL and its DocC navigation. Use contribution validation and independent review for final evidence.
