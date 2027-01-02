# The toolbar Web run test checks the URL before the output event is delivered

- **Result**: in-contract

Two Windows runs of the editor suite failed at SwiftToolingTests.swift:205. The expected URL was still nil when the recorded command was already present. The isolated test may pass. The mock records a command before it awaits the output callback that opens the URL. The callback then needs the main actor. Observing the command is not evidence that the callback has run.

Wait for the recorded asynchronous operation to finish in the test. Retain the assertions for the Web command, Play state and exact URL. Limit the change to test synchronization. The expected behavior and product code are unchanged.
