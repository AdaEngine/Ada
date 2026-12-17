# Connect local Codex from Studio Web

**Created** 2026-12-16

**Status** Draft for approval

## User Scenarios & Testing

### Connect from Your assistant

1. A user signed in to Ada Cloud opens **Your assistant** in the local Playground.
   The test server has a supported Codex installation. The user sees
   **Sign in to Codex by device code** where the CLI instructions currently appear.
2. The user selects the button. The dialog shows the one-time code, **Copy code**,
   **Open OpenAI sign-in**, and **Cancel**. The official page opens in a new tab.
3. The user confirms on OpenAI's page. The dialog shows **Codex connected** and
   selects **Local Codex**. The user can choose an available model in the same dialog.
4. The user cancels or the code expires. The dialog clears the code and offers a
   new attempt. An existing Codex connection continues to work.

### Scope and edge cases

- The feature is for the loopback development launcher and the Codex installation
  on that machine. Hosted Studio keeps its separate ChatGPT plan connection flow.
- A user who is signed out of Ada Cloud sees the existing sign-in guidance.
  An unavailable or incompatible Codex installation has a concise status message.
- A second tab cannot start another attempt while one is already active. Closing
  the settings dialog cancels its pending attempt and clears its displayed code.
- The UI uses existing Studio controls and supports English, Russian, keyboard
  and touch input.

## Requirements

### Functional Requirements

- **FR-001.** A signed-in user can start and complete Codex device authorization
  from the browser without running a terminal command or restarting Playground.
- **FR-002.** The dialog shows the official verification destination and supports
  copying the one-time code. The user enters it on OpenAI's page.
- **FR-003.** The dialog shows pending, connected, cancelled, and recoverable error
  states. A retry requests a fresh code.
- **FR-004.** On successful Codex account verification, refresh the local model list,
  select Local Codex in the initiating dialog, and keep it available on a future
  server start under the same local setup.
- **FR-005.** Only the initiating Ada Cloud session at the trusted local origin can
  inspect or cancel an attempt. Codex stores and refreshes ChatGPT credentials on
  the host. Browser responses, logs, project files and clipboard actions carry no
  access tokens, refresh tokens or private polling credentials. The copy action
  copies the user-facing code only.
- **FR-006.** A browser-linked local connection is available to the Ada Cloud
  account that linked it. Existing CLI-enabled installations keep their current
  startup and access policy.

## Success Criteria

### Measurable Outcomes

- **SC-001.** A complete browser flow from the existing dialog makes Local Codex
  selectable without a server restart.
- **SC-002.** Cancel and expiry each clear the code and allow a fresh attempt.
  Concurrent requests leave at most one active attempt.
- **SC-003.** A signed-out request, a different session and a foreign origin
  cannot access an active attempt. The hosted settings do not advertise this flow.
- **SC-004.** The dialog remains readable and operable in English and Russian at
  desktop and narrow widths, including while waiting for OpenAI.

## AdaEngine Design

The local Cloud launcher owns the browser-facing authentication flow and uses the
[Codex app-server device-code protocol](https://learn.chatgpt.com/docs/app-server#3b-log-in-with-chatgpt-device-code-flow).
Keep the Codex process associated with an attempt until it completes, is
cancelled, or expires. Derive connected status from Codex account verification
and model availability. Use the existing local origin and Identity checks.
Persist the owning Ada Cloud account and the enabled preference in local
development state. Keep verification details in memory for the active attempt.

The [interactive proposal](proposal/index.html)
shows the button and code states in the existing dialog. The dialog uses the
current Studio theme and the same button roles as its ChatGPT plan controls.

Update the **Local Codex** section of the [Studio Web Development guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWebDevelopment.md).
Keep the guide linked from the Studio Web documentation. Cover installation,
device-code eligibility, the browser sequence, and expiry. Verify the guide
links and exercise the browser flow on the loopback development stack.
