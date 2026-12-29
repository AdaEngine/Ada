# iPadOS Studio native extension build failure

- **Result**: in-contract
- **Verdict** valid
- **Severity** high

The `ipad-simulator` job for [PR #349](https://github.com/AdaEngine/Ada/actions/runs/52564263341/job/162639259508) fails to compile `EditorNativeExtensions.swift` with Xcode 26.6. `FileManager.homeDirectoryForCurrentUser` is unavailable in iOS. The failure is present in `2c42af513` on `main`.

The native extension approval store resolves `LOCALAPPDATA` first, then the user Application Support directory, then the current home directory. The store is compiled in shared Studio code. Use the Foundation home-directory API available on iPadOS for the final fallback and preserve the directory precedence and approval keys.

Build the `AdaEditor-iPadOS` scheme in Debug for an iPad Simulator. Use the production iPad smoke test from `script/shader_graph_apple_validation.sh`. Start the PR from `main` and keep release 1.2.0 on its current commit.
