# Linux Studio CLI dispatch does not compile

- **Result**: in-contract
- **Verdict**: valid
- **Severity**: high

The [signed Linux worker job](https://github.com/AdaEngine/Ada/actions/runs/51808692308/job/160168410045) reaches `EditorCLIWorkspace.swift` and fails to compile its reference to `EditorCLIProjectCommands`. This file has compiled the workspace server on Linux while the project-command handler remains implemented for macOS and Windows. The same source mismatch exists on both sides of #311.

Match the dispatcher branch to the handler's platform guard and return an unsupported-platform response on Linux. Preserve the supported desktop implementation and the existing Linux workspace commands. Run the signed worker build again and the desktop project-command tests. Route the latter through the contributor runtime check for this source path.
