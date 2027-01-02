# Feature Specification: Ada Studio Windows Installer

- **Work item** `081-windows-studio-installer`
- **Created** 2026-12-29
- **Status** Draft for approval
- **Input** Replace the dated Windows Setup interface with a playful Ada Studio installer that handles an open editor before replacing its files.

## User Scenarios & Testing

### User Story 1: Install Ada Studio (P1)

As a Windows user, I can install Ada Studio from a single offline setup executable and open it when the operation completes.

1. Given a fresh install, Setup shows the version, architecture and default per-user destination. The user can choose a supported alternate folder, start installation, or cancel.
2. Given a valid destination, Setup displays current work as it extracts and stages the packaged release. On success it offers **Open Studio** and **Close**. Launching the editor is an explicit action.
3. Given an invalid, unrelated or unwritable destination, Setup identifies the problem, keeps the selected path visible, and lets the user correct it.

**Independent test.** On clean Windows x64, install the offline Setup in the default folder and in a user-selected path with spaces. Verify the Start menu entry and launch the installed editor.

### User Story 2: Update an existing installation (P1)

As a Studio user, I can update the installed copy without losing work or leaving a mix of old and new binaries.

1. Given a recognized installation, Setup displays its installed version, target version, and folder. **Update** preflights the destination before Setup changes the active installation.
2. Given Ada Studio still has a process running from this installation, Setup pauses and tells the user to save and close Studio. **Check again** repeats the check. **Cancel** exits cleanly.
3. If an unrelated process or a late file lock prevents replacement, Setup displays an actionable failure and preserves or restores the previous usable installation. If restoration itself fails, Setup preserves the backup and tells the user where to find it.

**Independent test.** Start Studio from the installed path, including a background editor process without a window. Verify Setup pauses before replacing files. Close the processes, retry using the same destination, and verify the installed version and project access. Reproduce a file lock during the final replacement and validate recovery.

## Requirements

- **FR-001.** Ship the Windows x64 graphical Setup as a downloadable, self-contained, per-user installer. It must start on a supported clean Windows system with no Studio, Swift, Python, or network connection.
- **FR-002.** Provide localized English and Russian states for first install, update, waiting for Studio to close, progress, recoverable failure, and completion in one window. The version and folder come from the package and the selected local installation.
- **FR-003.** Check running instances associated with the selected installation before replacing it, including background instances. Do not terminate processes automatically. If a DLL locks the update, explain the action needed and offer **Check again**. An update cannot proceed by skipping a locked file.
- **FR-004.** Stage the complete payload separately from the active installation. Validate the staged payload, replace it as a unit, and preserve the previous version if extraction, validation, cancellation or replacement fails. Recheck for a race immediately before replacement. Allow cancellation during staging and defer close or cancellation during the final directory switch.
- **FR-005.** Preserve projects, existing user settings, current-user Start menu and Windows uninstall integration. Limit cleanup to installer-owned paths. Keep the portable ZIP and the existing CLI release-install contract available.
- **FR-006.** Use Studio's dark theme, existing fonts and Material Symbols, plus the published Playground illustration as decorative art. Honor Windows high contrast and reduced motion. Controls support pointer and keyboard input, visible focus, meaningful accessible names and live status updates. At compact widths and elevated scaling, artwork yields space before text or actions.
- **FR-007.** Reuse the packaged ZIP installer's path, staging and recovery behavior where applicable. Keep the UI and package bootstrap independent of the installed editor and avoid requiring an editor window or toolchain during setup.

## Success Criteria

- **SC-001.** The offline Setup installs and launches Studio and registers a usable Start menu shortcut and uninstall entry under the current user. The portable ZIP and release CLI still install through their usual entry points.
- **SC-002.** A running editor and a locked library each block replacement with a readable recovery path. After retry, the new editor can open an existing project. Failure after staging leaves the previous version usable or leaves a preserved backup with a clear recovery location if the system prevents restoration.
- **SC-003.** The Windows setup window remains usable at default and enlarged display scaling in English and Russian, including a long path, a locked-file state, visible keyboard focus, and progress on a real installation. Verify the high-contrast and reduced-motion paths.

## AdaEngine Design

### Visual direction

This is a compact installer for creators, in Ada Studio's visual language with playful artwork around the controls. Antislop dials are **Energy 3 / Rhythm 3 / Motion 1**.

- Use the existing Playground astronaut, planet, flag, heart and star from [the single-player illustration](../../Editor/WebUI/assets/playground/tags/single-player-v1.png). The large astronaut and unequal peripheral stickers give the window its uneven visual rhythm. The figures never enter the text or action area.
- Use a single panel with Studio surface and text roles. It gives the installation task one consistent place through the entire flow. Studio blue marks the primary action and progress. Amber and green communicate waiting and completion together with explicit labels.
- Keep Cal Sans for the existing Studio display identity, Open Sans for readable Cyrillic and Latin copy, and JetBrains Mono for folder paths and optional technical details. Use Material Symbols for status and the existing app icon in the title bar.
- Keep the panel, primary action and reserved content spacing consistent across states. Reduce the surrounding art to a small header composition when space is limited. Decorations are static, with movement limited to real operations such as progress feedback.

![Update screen with Playground artwork around the Studio setup panel](proposal.png)

[First install](proposal-fresh.png) · [Running editor](proposal-blocked.png) · [Staging progress](proposal-progress.png) · [Completion](proposal-done.png) · [Compact English layout](proposal-compact.png)

These are static rendered designs. The depicted release versions match the current upgrade example. Progress fill illustrates placement only. See the [visual checks](visual-verification.md) for what was rendered and what needs native verification.

### Existing behavior and ownership

The released graphical setup copies files directly into the destination. The separate [packaged Windows ZIP installer](../../script/install_studio_windows.ps1) already preflights running applications, stages the payload, and attempts directory replacement with backup restoration. The graphical setup should expose that install behavior in an independent native window. Packaging owns the offline executable, payload and release integration. The installer service owns destination validation, progress, retry and recovery. The window owns localized interaction and presentation. The released `adastudio install` command retains its separate approved contract.

### User documentation and evidence

Update the Windows installation section in the [Ada Studio CLI guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioCLI.md) and link it from the [Studio Guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md). Explain the offline executable, folder selection, recovery when Studio is running, and the portable ZIP route. Verify the documented first-install and update examples with the packaged executable. Run the existing DocC and offline catalog checks and refresh the bundled guide through the documentation generator.
