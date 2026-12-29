# Feature Specification: Ada Studio CLI Setup

- **Work item** `080-studio-cli-setup`
- **Created** 2026-12-29
- **Status** Draft for approval
- **Input** Notify users when the Ada Studio CLI is missing and let them configure its executable path.

## User Scenarios & Testing

### User Story 1 — Set up the missing command (P1)

As a standalone desktop Studio user, I can see when `adastudio` is unavailable and start setting it up from the notification.

**Independent test.** Open a project in a complete standalone Studio distribution from a clean user environment with no command on `PATH`. Use the notification to install the command, then run `adastudio --version` in a new terminal.

1. Given automatic discovery finds no installed command, the first ready workbench shows a dismissible in-app notification. **Install…** installs the bundled command for the current user when available. **Set path…** opens the global CLI settings directly.
2. Given the bundled launcher is missing, **Install…** opens the official CLI installation guide. The settings page remains available to select an existing copy.
3. Given setup yields a usable selection, Studio removes the warning and displays the command status in settings. If setup fails, Studio explains the problem and keeps the recovery actions available. A stale manual override still needs to be corrected or cleared after installation.

### User Story 2 — Use an existing CLI executable (P1)

As a desktop Studio user with my own copy of `adastudio`, I can save its full path and check that Studio can run it.

**Independent test.** Save the path to a working CLI from a folder with spaces, check its version in Studio, reopen Studio in another project, and clear the path to restore discovery.

1. Given an existing CLI, I can type or paste its full path, or select the file where the native file chooser is available. After saving, the override applies to every Studio project on this machine and survives a restart. **Check CLI** reports the version from that executable.
2. Given a directory, missing file, or non-executable path, saving reports the problem next to the field and retains the previously saved selection. If a previously saved file disappears, settings identify that path as unavailable and allow correction or clearing.
3. Given an empty saved path, Studio uses automatic discovery again. A working discovered command suppresses the warning even when no override has ever been saved.

## Requirements

- **FR-001.** Make CLI setup available in standalone Ada Studio for Windows, macOS, and Linux. The CLI settings page is under **Settings → General → Ada Studio CLI** and is available without an open project. App Store, mobile, and browser editions omit this setup.
- **FR-002.** Resolve a saved absolute executable path before automatic discovery. An unavailable saved override stays visible as unavailable until edited or cleared. With an empty override, check the normal command name (`adastudio.exe` on Windows, `adastudio` on macOS and Linux) in trusted lookup locations used by the current user: the effective `PATH`, plus the installation mechanism's persistent user `PATH` on Windows or `~/.local/bin` on macOS and Linux. Skip relative and empty search entries. Track the bundled launcher's availability independently so an unregistered copy can be offered for installation.
- **FR-003.** Check once as the first project workbench becomes ready and refresh after setup or a committed settings change. Show at most one in-app warning per application session while the CLI is unavailable. Dismissal suppresses repeated prompts for the session, and settings remain reachable. A newly valid selection clears an existing warning. Distinguish missing installation from an unavailable configured path, and keep the workbench usable throughout.
- **FR-004.** Offer **Install…** and **Set path…** in the notification. Reuse the current-user installer behind the application menu when the launcher is present. If the launcher is absent, open the official guide's installation section. Report installer or browser-opening failures with an actionable message. Refresh status after the installer finishes, and explain when terminal sessions need to be reopened.
- **FR-005.** Store the override in the local user preferences. The settings page shows a labeled editable executable path, a file chooser on Windows and macOS, and the resolved availability. An empty field saved with **Apply** enables automatic discovery. A path containing spaces, non-ASCII characters, or a symbolic link to an executable is usable. Show localized inline feedback for invalid paths without discarding the draft.
- **FR-006.** **Check CLI** runs the resolved executable with `--version --format json` and reports the verified CLI version or a readable error. Start the selected executable directly with bounded, asynchronous execution. Invoke it only on an explicit check, never during discovery or save. Ignore a delayed result when the selection has changed. Check uses the saved selection and makes unsaved changes clear.
- **FR-007.** Use the current desktop notification cards, settings layout, themed controls, and English and Russian localization. Actions and text editing work with pointer and keyboard. Long paths and localized messages remain readable in narrow windows, and field errors are conveyed in text.

## Success Criteria

- **SC-001.** In a clean desktop environment, open two workbenches and observe a single session warning. Select **Install…**, verify the warning clears after a successful install, and run `adastudio --version` from a new terminal. With the launcher missing, exercise the installation guide and **Set path…** actions.
- **SC-002.** Save a real executable in a folder containing spaces, check its reported version, restart, and repeat the check in another project. Confirm that an invalid edit leaves the previous selection usable. Remove the saved executable, confirm settings explain the problem, then clear the field and verify automatic discovery restores the working installed command.
- **SC-003.** On each supported desktop host verify automatic discovery, absence of duplicate prompts, and no CLI process launch during discovery or saving. Verify the setup is absent from unsupported editions. Capture English and Russian notification and settings states, including a focused field, long path, and inline error.

## AdaEngine Design

### Current behavior and ownership

AdaEditor's application menu already installs the bundled CLI for the current user. Windows updates the user `PATH`. macOS and Linux create the user's launcher and update shell configuration. A packaged CLI can be present without registration, and a GUI process can inherit an older `PATH` after installation. Keep one desktop resolver for notification and settings status so both surfaces agree immediately after installation.

AdaEditor Tooling owns launcher lookup, the existing installation route, and the direct CLI check. The desktop notification center owns the warning and routes its actions to installer presentation or global settings. The General settings tree owns navigation and the local preference. In-process Studio project operations continue to use their existing services. CLI command syntax and release packaging keep their existing contract.

### Studio interaction proposal

Use the existing compact desktop warning card and General settings layout. The settings field uses the same bordered input and browse control as neighboring tool-path settings. The proposal shows the missing-command card, a selected CLI with a successful check, and the invalid-path feedback in Russian using the Studio theme and Open Sans.

![Ada Studio CLI notification and settings proposal](cli-setup-proposal.png)

Proposal SHA-256 `4a3f760c720b4eaeeb76009593d511e23fb82ba124809e1d6e741efbdbe45692`.

### User documentation and evidence

Update the [Ada Studio CLI guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioCLI.md) for standalone Studio users. Keep its existing DocC Topics entry and add a shortcut from the [Studio Guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md) settings section. Document the warning, current-user installation, path selection, version check, and returning to automatic discovery. Verify the guide's terminal example `adastudio --version --format json`, the equivalent Settings check, and the existing DocC guide and offline documentation checks. Refresh the bundled guide through the documentation generator. Update the Build and Play contributor reference and the existing CLI subsystem design with the accepted desktop setup contract.
