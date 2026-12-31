# A streamed answer rebuilds the whole chat

- **Result**: in-contract

The Windows editor suite and a focused rerun both reproduce 625 rebuilds
for a single response update in streamingRowIsolation. The existing limit
is below 100 for a history of 40 cards. The transcript reads every event
of the active session to decide which goal supersedes earlier proposals.
That read subscribes the whole list to each text change.

Project only the newest goal ID into the existing observable transcript
state. Keep the existing workflow rules and list topology checks. Test
that a revised goal still supersedes an older proposal and switching to
an empty chat clears the projection. No visible or interaction change.
