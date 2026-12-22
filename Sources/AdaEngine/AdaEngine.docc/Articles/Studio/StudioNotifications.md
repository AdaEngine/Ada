# Notifications and Activity

The bell at the bottom right opens the application-wide notification history and
Activity panel. Closing a toast marks it read and preserves its history entry.
Informational toasts hide after four visible seconds; warnings, errors, and
requests for attention stay until dismissed or resolved. At most three cards are
shown at once. The Notifications tab keeps up to 500 records for the current
Studio session. The next launch starts with a fresh notification history.
Notification settings and Activity history persist across launches.

Notification Settings controls system delivery, sound, and source categories.
System permission is requested only when the user enables delivery. Agent/build/
test results and requests for attention are delivered while the packaged app is
inactive. Foreground delivery uses the editor cards. No APNs registration or
remote push service is included.

## Recover from a project failure

When desktop Studio cannot prepare a Swift project or complete a build, open
the bell in the original project window. The card identifies the failed step.
Choose **Show log** to inspect the failed command in **Build**. The first
warning can be unrelated to the error. A cache warning followed by a successful
download needs no action.

For example, if Git cannot read its cached copy of Yams and dependency resolution
fails, select **Retry without cache**. Studio contacts the server, checks
dependencies again and continues preparing the project. This requires network
access. The shared cache stays on disk. A successful retry removes the alert
from the screen and keeps its history. If the retry fails, check the updated
reason before trying again.

On Windows, if MSVC requires a newer Clang and Studio detects the compatible
Visual Studio 2022 x64 tools, choose **Build with MSVC 14.44**. Studio uses
the installed tools and Windows SDK for this attempt only. If the button is
missing, check the version guidance on the card. Studio does not install
software or change your default compiler.

Choose **Fix with AI** to open the project's assistant. Review the request
appended to your current draft, including any text or files already there.
The new request includes a short summary. It does not attach the full log.
Select **Send** when ready. The current assistant mode and permissions determine
whether it can change files and run checks. Review the result of the next
build to confirm the repair. If the assistant connection fails, you can copy
the summary or keep using the log and local actions.

## Producing events

`EditorNotificationCenter.post` accepts a stable event ID, source, importance,
project label, operation ID, and serializable `EditorNotificationAction` values.
Reposting an ID updates its history entry without sending another system alert.
Actions route to the original project and session; never store a closure or an
unvalidated command in a notification payload. Streamed text and logs are not
notification events.

`EditorActivityCoordinator.begin/update/needsAttention/resume/finish` owns run
state independently of the selected chat. Supply a cancellation closure only
when the executor can stop the actual work. Late completion after cancellation
cannot change its terminal state or deliver a second result. On relaunch, saved
unfinished local operations become interrupted rather than appearing to run.

## iPad background execution

On iPadOS 26+, an executor may call
`EditorContinuedProcessing.shared.request(for:coordinator:)` immediately after a
user-started activity is registered. The activity must have a positive total work
count and a real cancellation handler. The executor must continue reporting
completed units; do not invent percentages for open-ended agent work.

The adapter registers before submitting, uses `.fail`, and reports foreground-only
fallback in Activity if registration or submission fails. The system owns the
Live Activity UI. Cancellation/expiration stops the executor. Waiting for user
input releases background execution; resuming the in-app operation does not
silently obtain another background grant. Finish is sent exactly once.

The existing ACP subprocess service is macOS-only and does not opt in. This
infrastructure does not add an iPad agent backend. iPadOS 18 remains supported
without continued processing. There is no WidgetKit extension or custom ActivityKit
presentation.

## Validation

Run from `Editor/`, using an isolated scratch directory:

```sh
swift test --scratch-path /tmp/adaeditor-notifications-build --filter 'EditorNotification|EditorAgentStreamingTests|EditorAgentTests|EditorAgentChatUITests'
```

For a controlled on-device check, build Debug with XcodeGen and launch with
`ADA_EDITOR_BACKGROUND_TEST=1`. Notifications settings then exposes **Run background
diagnostic**. Tap it, leave the app, observe the system Activity, and test both
completion and cancellation. It verifies 120 temporary file records over about
two minutes, reports real completed units, and removes its own temporary file.
The check runs only after the button tap. Scheduler acceptance and system UI must
be checked on the device; a simulator or successful build alone does not prove
background execution.

For local alerts, enable notifications in the packaged application, start a build
or agent run, deactivate the app, and inspect the result and Open action. Repeat
with notification permission denied and with the app relaunched from a delivered
notification. Verify that the original project/chat opens without duplicating the
event.
