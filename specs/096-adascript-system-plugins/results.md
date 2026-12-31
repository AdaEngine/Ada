# Evidence for desktop system plugins

## Build and isolation

Revision `f4b572c5b2626dea5ec811388c4f3d4978a5f87b222af101b7dfa4b3c2285cc0` was approved with both proposals. Work started from `29a83cfb95660fbefee68a4143fb4b58c6dabcf3` plus the existing worktree. Independent edits continued in that tree. Contribution checks use an isolated snapshot including pre-existing changes with the same design and plan, plus task-owned edits. The Windows host uses Swift 6.3.1, the Linux host uses Swift 6.3.2 under WSL x64. No personal projects, accounts, remote inference services or existing model servers are used by the fixtures.

Focused tests compile the modified modules, the full AdaEditor source target and actual Swift Testing suites using the local debug build descriptions. They link against cached dependencies. These runs exercise production code paths. They do not establish that the standard clean build, packaged application, other operating systems or UI acceptance checks passed. Test ZIPs go to disposable projects. Only the picker result is supplied directly to the host. Results below distinguish an actual model response from known fixture values.

## Behavioral tests

| Behavior | Red observation | Green and refactor evidence |
| --- | --- | --- |
| VM containment | Ambient file access was visible to tools. | Restricted activation, read-only tools, callback rollback, stale and foreign tickets, JSON and byte conversion passed alongside existing controller and animation tests. |
| Language | The compiler and Studio lacked the shared signatures and availability information. | Both suites pass a valid and invalid call in all nine families. |
| Source package and access | The API 5 source ZIP and granted file action were unavailable. | Inspection, consent, revocation after edits, rejected traversal, atomic create, dirty editor refusal, binary ranges, moving and removing, and junction or symlink checks pass. |
| Model Notes | HTTP jobs were unsupported. | Real local HTTP transfers verify split JSON records, a mapping change in a replacement ZIP, a stalled request, cancellation, a fresh request, all 256 byte values, download pause and validated resume, ETag mismatch, disallowed credentials and redirects. |
| Programs | The host rejected process jobs. A broken entry could also survive initial inspection. | One-shot and streaming invocations, a Unicode executable path, spaces, empty arguments, quotes, stderr, exit 7, duplex 64 KiB streams, timeout, replacement of a selected executable and ten supervisor retirement cycles pass. |
| Sockets | Opening a declared peer returned `unsupported` and two invalid declarations passed inspection. | System Probe exchanges split TCP records, UDP datagrams, fragmented UTF-8 WebSocket messages, ping/pong and binary data. Loopback TCP listen and UDP bind work. Ten cycles release both ports without late updates. Wrong directions and missing slots fail. |

The initial Linux run exposed stale UI dependencies. Rebuilding the matching UI description and UI modules resolved the initial crash. Tests on native Linux temporary files revealed that Foundation maps creation date to mutable ctime and that argument encoding needed explicit UTF-8 byte appends. Both were corrected. The full 13-test host sequence passed there in 21.5 seconds, including the three socket tests. Windows passed all three socket tests in 5.4 seconds. The matching AdaEditor object SHA-256 values were `a657c66b5cf6275ebc9bf3ee5492f47029b6dcd9e9ca9d0eaa0ab9dc73246da4` on Linux and `833130b975d037ce1bf275d7e8b2a2c6fd35fddded1e28e4694f22601c3f929b` on Windows. The separate low-level TLS checks on each host connected to an ephemeral self-signed loopback server and rejected the untrusted certificate with zero application bytes. They did not install a trust anchor.

## Live inference

Windows `SystemPluginChatLiveTests.installPromptSaveAndReopen` installed the source-only Chat Notes package, requested a two-word name for a small bridge lit by fireflies, saved `Firefly Bridge` and reopened the same UTF-8 bytes from the selected directory. The operation ran in 1.73 seconds against a temporary loopback `llama-server` on CPU with [Qwen2.5 0.5B Instruct GGUF](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF), Q4_K_M model digest `74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db`. The test stopped its server. The separate Ollama-style split-stream scenario used a deterministic server.

## Independent distributions

The desktop script in the separate TinyASR-Plugin repository starts a worker and handles readiness, chunk framing, partial, committed and replacement messages, pauses, finalization and cancellation. The VM test uses split replies, Russian previews and an explicit clean exit before the final result. Test releases use a new disposable signing identity and assets from verified protocol 4 packages. No release was published and no production trust key changed.

### Desktop speech package

The repository at `.build-tools/TinyASR-Plugin` has its own Git history. Changes there are `TinyASR.ada`, `package_voice.py`, `README.md`, `test_package_voice.py` and `tests/TinyASRContract.swift`. The recognizer stays in its Rust worker. The new provider is a signed API 5 service. The Studio host retains the existing composer and the reviewed-publisher requirement.

On Windows and Linux x64 a temporary signed release recognized the supplied offline bridge recording, including a preview. Reinstalling a package with a changed script produced the `Updated ` prefix after renewed consent. The second release used the same Studio build. The Windows speech suite passed both scenarios in 31.52 s. The Linux group passed 14 cases in 22.81 s, including the previous signed speech and animation compatibility cases. The AdaEditor object SHA-256 values for this run were `81615755bd8b015a04da9570e621073fa488648b48110f54d6d505297629288b` and `e5ad0bd75606a7da5fb084cee4a290fe92959e6242fbd8e1cfab46cf34aace06` respectively. These are fixture results. There was no microphone recording, personal draft or automatic message delivery. Live multilingual timing and microphone acceptance under SC-05 remain unverified.

### C++ entry point and pointers

The developer example has an AdaScript entry, a C ABI adapter and a second native dependency. The test host re-entered the real native helper entry point. The script allocated a buffer, passed the handle back to the library, used a bounded view and verified byte changes. Inspection performed no library initialization. Release invalidated aliases. The lifetime log verified cleanup, including retained objects at shutdown. The other cases exercised a failed worker, a stalled worker and changed dependencies. Each host passed all three scenarios. The first Windows run exceeded its startup deadline while hashing the running editor. The helper now uses the current executable identity. Programs chosen by users still have their contents verified.

| Host | Elapsed | AdaEditor object SHA-256 |
| --- | --- | --- |
| Windows x64 | 18.49 s | `646272563a64914b54c58d32ee024bc5380e6c68e00041578917506a31298dbe` |
| Linux x64 | 13.66 s | `89baa7e8a6745566538b6a610c1bc93c6f3ff07591501e02800c9b12204b57d3` |

The helper protects Studio against ordinary library failures. A native library or selected program runs with the operating system rights of the user. No private seed, pre-approved publisher or machine binding ships with the source examples.

### Authoring workflows

The four directories `ada-plugin-authoring`, `ada-studio-panels`, `ada-studio-system-plugins` and `ada-studio-native-extensions` are identical in the separate AdaAgentPlugin repository under `plugins/ada-studio/skills` and in `Editor/Sources/AdaEditor/Assets/AgentSkills`. All four passed metadata validation. The Windows host listed and read all four via `editor.skills.list` and `editor.skills.read` and via the Studio CLI commands `skill list` and `skill show`. The panel recipe loaded a scene binding. The production ZIP installer recognized Note, Model Notes, Chat Notes, Service Status and System Probe. Note wrote `Hello` to a temporary selected folder with spaces and Cyrillic characters.

The durable decision is [ADR-0044](../../Documentation/ArchitectureDecisions/0044-studio-system-plugins.md). Number 0043 was taken by conditional compilation during this work. The guide classification check passed for 95 guides, 88 topics and 32 Studio IDs. The generated D: worktree catalog passed its 78-guide check. DocC conversion used Swift symbol graphs and Linux DocC because of a Windows filename limitation. Both the static article and its data page were emitted.

## Follow-up from review

- Retain the tool and event through collection. A focused VM run delivered 768 callbacks with about 24 MiB of cumulative JSON, checked HTTP fields and loaded the five examples.
- Check grant generation and source bytes, invalidate sessions in other windows and bind private storage to the project and package origin. Reject source and signed identity collisions. Verify the destination directory identity again at commit.
- Match the combined permissions for transfers, copy and destructive operations in static and runtime checks. Only approved HTTP metadata and a localized error message reach the script.
- Prevent a pending file operation and generation from racing in either example. Use the actual manifest ID for manual installation. A user can also view a signed plugin’s effective access after enabling it.

The developer requested a reduced test scope. Focused results are reported separately from the contributor release gate. The available machines cannot establish macOS runtime behavior, physical microphone targets, mobile compatibility or a complete cross-platform validation matrix. SC-02, SC-05 and SC-06 remain partial. There is no hosted CI, production signing, publishing or installation into the user's existing Studio.

## Local distributions and rendering

The Windows developer build was produced in the primary working tree through `python ada_tool.py build studio --debug --scratch-path .build-tools/plugin-096/swift --jobs 6` with Swift 6.3.1. The invocation used the installed VS 2022 toolchain, an isolated tool cache and the checked-in Gravity sources. The default MSVC installation required a newer Clang, and a shared Gravity cache predated the current lifetime API. These overrides were local to the build process. The Windows build logged existing compiler warnings and some `DecodingError.dataCorrupted` diagnostics from compiler tooling, including on successful exits. The first debug executable had SHA-256 `99d70faa6b60ef4c5e01de82e0047d75c5042956b6dbb3a2cd01c38a737cb704` before GUI subsystem staging.

The local artifacts are under `.build-tools/plugin-096/`. The distribution is a developer build without a production signature. Staging uses the repository Windows packaging and verification tools without changing an installed copy or creating shortcuts. For the extension version check the developer version is `0.0.0`. The first staging label `local-096` was unsuitable for that comparison. Its local receipt was corrected.

| Artifact | SHA-256 |
| --- | --- |
| `AdaScript-Plugin-Kit.zip` | `473d2f1929f0c453fbb73e6786fe43e1b82198d700fc5987cf490d9147d00baa` |
| `Native/NativeBuffer-windows-x64.zip` | `e2b570637893190b34ca0389977e4b254c4ee0f3d4d1d932ca98a134133cc337` |
| `Native/NativeBuffer-linux-x64.zip` | `db88ef2c338f6ad067fb2c0ac49490eb5bcc34b882e85c3f15ab62d4a55b2219` |

The kit contains 65 files including six installable source ZIPs, both native builds, the public header and adapter, independent provider sources, the four skills and a Russian walkthrough. The demo publisher fingerprint is `3e082caa13e9f4db4fc31e6dc30a22a3f44b7f64bbe0cbd6b61afec8fe2ce84c`. Local checks verified the payload hashes and both Ed25519 signatures. A temporary signing key was discarded. No production trust was added. The updated guide distinguishes local edits from a changed ZIP, which must raise the tool version.

### Rendered states

The 14 PNGs under `.build-tools/plugin-096/visuals/` capture production Studio views in an isolated Linux Xvfb session under WSL using the Vulkan renderer and Mesa software rendering. The harness mounted real views, supplied picker results for disposable resources and drove production actions. It did not automate the OS file chooser or capture a physical Windows or macOS screen. The harness reported a missing default project asset directory at startup. The Studio resource bundles, fonts and controls rendered. The host is in Russian and the sample plugins own their English text.

- `review`, `selected` and `program` show the unbound and bound folder, endpoint and program warning with argument choices.
- `panel`, `generating`, `cancelled` and `saved` exercise the Model Notes panel on a temporary loopback port with a controlled response. `granted` and `revoked` show the settings and effective rights.
- `paused` and `file` show Download suspending and resuming a transfer. The resulting 256 bytes matched values 0 through 255. The other five source ZIPs were accepted by the installer. `chat` shows Chat Notes.
- `verified` and `released` show the shipped Linux Native Buffer ZIP after C++ verification and explicit release. The Windows portable executable also opened the signed Windows adapter in its real helper using a temporary extension store and the original signed payload. A four-byte write at offset four of an eight-byte allocation, readback, verification by the original C++ library, release and rejection of the expired handle succeeded. The first temporary store used a Windows short-name alias, which failed the canonical path check. Passing the resolved path used by Studio fixed the fixture.

### Final corrections

Both project and signed tools check the registry of open Studio windows before destructive file changes. An open document must be saved and closed in every window. Reinstalling an identical signed package keeps its mounted panel and grant. An actual release change still retires prior sessions. The independent reviewer identified both cases.

Scoped `git diff --check` passed in all three working trees. SwiftLint in strict mode passed for the 70 task Swift files with CRLF normalized only in temporary inputs. Two existing CRLF sources produced incorrect line numbers when linted directly. Their working-tree line endings were preserved. The final guide and offline catalog checks passed. Linux DocC emitted the updated article and a 62,575-byte data page.

The focused Linux integrity suite passed its three checks in 3.14 seconds after the final change. The file edit was rejected while the document was open first in the original window and then in another workbench under a different relative name. It succeeded after closing the document. The AdaEditor object SHA-256 was `9ad9ce05c5f447bea2e1fe230e36d9c2d33f3eae7f037861b946eb2d4c55b56a`.

### Final Windows bundle

After T031, `ada_tool.py` returned success for the Windows x64 Studio build in 695.91 seconds. The raw AdaEditor executable was `8f88fb23ebcc525884690ae92640cbfcad18394d687bf42ed882d9bfb5950bda`. The staged directory is `.build-tools/plugin-096/AdaStudio-0.0.0-windows-x86_64/`. The official packaging checks passed. The staged `AdaEditor.exe` SHA-256 is `a19bce93849122b3b71e19c745875008c13488c9d767a1855674963c1a66e009`, and `adastudio.exe` is `6582e2c5b2ac791873e400f2347c5fbc8c47bf094dc64253f98397edcfa5ee0f`. With only System32 on PATH, the packaged CLI listed and opened the four skills. Both locales, 78 guides and all four skill sources matched their source files. The staged AdaEditor native helper completed the signed Windows adapter sequence above, including the expired handle check.

The standalone `PluginPlayground` project was created with Studio's AdaScript template and a private recent-project store. Its run target is Windows and MCP is disabled for this example. The packaged CLI inspected the project and installed each of the six source ZIPs through `adastudio plugin install`. `plugin list` discovered the six expected IDs, and `validate` succeeded. The executable digest was unchanged. Each installed source file matches its ZIP. No plugin was enabled. The optional portable project archive `.build-tools/plugin-096/PluginPlayground.zip` has 28 files, SHA-256 `43701f533a0e7795e333b38d661c408e5c6c5d2e57d6e823655107ae7d13e09b` and a Russian walkthrough.

## Contributor status

Spec Kit design and plan checks passed. The analysis was refreshed for T031 and the code gate passed. T013, T023 and T024 remain open for live-device checks and formal release evidence. The review profile stopped at its prerequisite checks. It reports no configured owning Python suite and requires runtime smoke, platform matrix and dependency review commands. The SwiftPM change adds a local C target linked to OS libraries, without adding a remote package. The focused build, CLI verification and sample runs described here do not certify the full profile.
