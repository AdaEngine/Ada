# A streamed message rebuilds transcript history

- **Result**: in-contract

## Reproduction and expectation

On Windows, run the existing EditorAgentTranscriptTests.streamingRowIsolation case. Append text to the last of 40 formatted messages. The list topology and old row should remain stable and fewer than 100 UI nodes should rebuild. With the new workflow cards from the base branch, the test counts 625 rebuilds. The same failure occurred in the full editor run and six isolated runs. This blocks the Windows publication check.

## Cause and scope

EditorAgentTranscript.body reads activeSession.events to find the newest workflow goal. Observation invalidates the parent whenever a token arrives. The transcript state already processes those events and preserves row identity. Publish only the workflow events there and leave goal selection with the existing presenter. Keep goal supersession and session changes covered. This is a performance regression within the existing row isolation contract, with no change to interaction or rendering design.
