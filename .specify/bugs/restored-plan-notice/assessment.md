# Restored assistant error above the composer

- **Result**: in-contract

The local workspace snapshot saved before the server restart contains an undismissed run error with the text shown above the composer. Opening an existing project restores the event, and the composer uses it as a current status message. It can appear before the user sends a new request.

Keep the saved event for diagnostics. Show run error notices above the composer only for errors recorded during the current opening of the project. Preserve the existing lifetime of A2UI feedback and keep showing new failures.
