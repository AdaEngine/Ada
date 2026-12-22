# Windows Codex discovery test isolation

The Windows Studio suite fails at EditorWindowsACPTests.desktopCodexDiscovery when Codex is also installed through npm under the actual user profile. The test passes a temporary environment and home to catalog discovery but the launch environment builder restores the process home. A real npm shim then wins over the temporary desktop install after the simulated version rotation.

Reproduce with the Windows ACP suite on a machine with a home npm shim. The test expects the remaining temporary executable after removal of the latest version. Keep production path precedence, make the launch home injectable like the catalog home, and exercise both code paths under the same test root. This is a verification defect within the existing contract.

- **Result**: in-contract
