# Stale assistant error during a subsequent run

- **Result**: in-contract

## Reproduction

A ChatGPT Plan turn emits an error. Start another turn in the same conversation. The old error remains above the composer while the new turn runs and after it succeeds.

## Root Cause

The composer displays the newest error in the whole conversation. Starting a turn does not retire previous notices. The local runtime's explicit `interrupted` reason also falls through to the generic Plan availability error.

## Remediation

Dismiss previous notices in the running conversation when the next turn starts. Retain the underlying events for diagnostics and A2UI feedback. Display interruptions with the existing interruption message. Follow the production local streaming path in a regression test with a fixture provider.
