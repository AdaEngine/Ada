# AdaScript system services for desktop Studio plugins

**Work item** `096-adascript-system-plugins` · **Feature** · **Created** 2026-12-31 · **Status** Proposed for human approval

A developer should be able to ship a useful plugin to someone with an existing Ada Studio installation. The package contains an inspectable `.ada` entry point that makes the decisions. Studio supplies reusable services and checks access. The developer can change the model, wire protocol, panel or native implementation by updating the package alone.

The proof is one unchanged Studio build per supported OS. It runs a new desktop TinyASR package, a separately authored model client and an external C++ example wherever each is supported. A manifest that selects provider code compiled into Studio fails this test.

## Clarifications

### Session 2026-12-31

- Q: Which programs receive these new APIs first? → A: Only desktop Ada Studio plugins. Games and exports stay outside this feature.
- Q: How should scripts use a pointer returned by a native library? → A: Pass it back to the library, read and write a buffer by byte offset within its bounds and release owned memory explicitly.
- Q: Which integrations must prove independence? → A: Migrate desktop TinyASR to AdaScript and demonstrate a separate language model plugin.
- Q: Which programs may a plugin launch? → A: Signed executables supplied by the package and a specific local program selected by the developer on that computer.
- Q: Which hosts are required? → A: Files, networking and selected local programs on Windows, Linux and macOS. Signed C/C++ extensions and TinyASR initially on Windows and Linux.

## User Scenarios & Testing

### 1. Build Model Notes entirely in a plugin (P1)

An author creates a panel with a model name, a prompt, Generate, Cancel and Save. It can list previously saved notes. The author writes the request and response logic in AdaScript and ships a source ZIP. This is the shortest way to check that an independent model client is viable.

**Independent test.** On each desktop, install the ZIP on a stock build. Select a folder outside the project, enable the displayed endpoint and send a prompt to an already running local model. Use a deterministic local server as a separate test for fragmented responses and errors.

1. Before approval there is no request or file access. Generate sends only the chosen model and prompt. The panel displays successive text fragments while the editor remains usable.
2. On completion the user can save the answer as UTF-8 in a new subdirectory and reopen it. A binary download can be saved byte-for-byte to the same approved root.
3. Cancelling leaves the prompt available. Malformed JSON, a missing service, a policy denial and a model error give distinct outcomes. A response arriving after cancellation cannot overwrite the next answer.
4. Replace only the plugin to change the response mapping. Repeat without Python, a VS Code extension, an Ada AI account, a custom Cloud tool or an editor rebuild.

### 2. Keep desktop dictation independent (P1)

A developer ships a signed TinyASR update containing real AdaScript behavior. The user keeps the existing microphone, language, preview, Done, Cancel and Undo workflow. This proves an extension can supply a service without requiring a panel.

**Independent test.** Use production installation and explicit project enablement on Windows x64 and Linux x64. Dictate offline in English, Russian and Ukrainian in both chat surfaces. Record a separate automated run with an authorized audio fixture.

1. The user starts a take. The installed script selects the declared worker and language, interprets its replies and returns preview and final text. A pause never submits a prompt.
2. Done inserts once into the original draft. Undo restores the previous text and attachments. Cancel, focus loss, a newer draft, a conversation change, project closure or revocation releases capture and discards late text.
3. A changed script can interpret a different worker reply on the same host. A missing, invalid or inert entry script cannot silently use a built-in implementation. Normal typing works without a provider.

### 3. Connect a tool to a program and a socket (P1)

A developer wants to run an installed CLI once, then keep a helper running for an interactive session. A second mode talks to a local service over a socket. This covers both short commands and long-lived services.

**Independent test.** Bind one executable through the OS picker. Exchange text and binary data with a fixture in a Unicode path containing spaces. Exercise a nonzero exit, timeout and cancellation. Exchange a framed TCP message, UDP datagrams and WebSocket text and binary messages with local peers.

1. The selected program receives the exact argument vector. The script can inspect output, errors and exit status, write to stdin, close it and stop its own child.
2. A port, executable or direction outside the grant is denied before the operation starts. Changing the selected file requires a new review. A copied project has no usable machine-local binding.
3. Disabling the plugin closes owned connections, local listeners and supervised children. A second plugin keeps working.

### 4. Use a C++ library from AdaScript (P1)

A plugin author packages a C++ library, its adapter and private dependencies. A script calls a function that returns native memory and modifies that same allocation before handing it back. This checks capabilities a one-shot command cannot provide.

**Independent test.** Build a small library separately from the editor. Its allocator supplies eight bytes, its verifier reads the same pointer and its release function counts destruction. Install on both signed hosts.

1. The script writes four bytes at offset four. The library observes the expected bytes and pointer identity. A view of that range reads the same data.
2. A four-byte write at offset five fails without modifying memory. Read-only, null, foreign, expired and wrong-type references fail deterministically.
3. Explicit release destroys the allocation once. Aliases become invalid. A second release reports an error. Forgetting to release a second allocation triggers cleanup on normal unload. A crashed helper invalidates all its handles while Studio and unrelated tools keep working.

### 5. Find the right plugin workflow (P2)

A new author asks Ada Skills for a game integration, a Studio panel, a system tool or a native extension. The selected guidance names the correct package, entry point, limitations and a working example.

**Independent test.** Give each request to a fresh client using the distributed skills and to Studio using its bundled copies. Check that the generated artifact loads in its intended host and that a game request does not acquire editor privileges.

### Edge cases

- A picker is cancelled, a path disappears or is replaced by a link, a file is already open for editing, a destination exists, a quota is reached or a download is interrupted. Preserve the previous file and return a specific result.
- Streams can split UTF-8 characters, length prefixes or JSON records, or contain several messages in one read. Empty data, EOF, malformed data, timeout and cancellation are distinguishable.
- Invalid updates leave the last verified installation intact. A changed executable or stale permission dialog cannot authorize different bytes. Active jobs cannot publish into a later plugin generation.
- Duplicate tool identities, missing dependencies, unsupported versions and incompatible architectures fail before activation. A provider with missing prerequisites explains recovery without interrupting unrelated work.

## Requirements

### Functional requirements

- **FR-01.** Every new system plugin has one executable AdaScript entry point, a unique identity and a versioned declaration of resources and requested access. Support panels and services. Discovery, installation, indexing, compilation and preview execute no package code.
- **FR-02.** A user reviews access before activation and can revoke it from Studio Tools. Bind decisions to this machine, project, plugin identity, approved content and effective resources. Show executable and native-code trust separately from script-level access. Prevent reuse across projects, releases or changed local bindings.
- **FR-03.** Provide scoped file and folder operations, UTF-8 and binary I/O, data-only JSON, managed programs, HTTP requests and downloads, streaming and sockets. A tool needs only the capabilities it uses. No implicit whole-disk, environment, microphone, shell or network access.
- **FR-04.** All external work is cancellable and bounded. A failed script callback starts none of its staged operations. Retire jobs, registrations and handles with the owning session. Reject stale or forged results. Report unsupported operations explicitly.
- **FR-05.** Support a signed native interface for declared functions, typed opaque pointers and sized memory views with explicit ownership. Keep native code and raw addresses outside the editor process.
- **FR-06.** The new TinyASR release supplies its own provider and adapts the worker protocol in its package. Preserve offline recognition, reviewed publishers, release consent and existing speech privacy rules. Independently ship Model Notes as a source-only plugin.
- **FR-07.** Static checks, completions, hover and runtime support agree on available operations, types, permissions, versions and target. Loading a project or granting an AI action never enables these services for gameplay, generators, read-only AI handlers or other script hosts.
- **FR-08.** Provide discoverable plugin skills, user guides and independently runnable samples. Keep existing project tools, galleries, animation extensions and previously installed speech packages compatible as described below.

### Key entities

| Concept | Meaning |
| --- | --- |
| Plugin revision | Plugin ID, package version, source and resources, platform, capabilities and, for signed code, publisher and verified payload identity. |
| Local grant | Effective rights and user-selected bindings reviewed for one revision in one project. Local paths and credential material stay outside project files. |
| Session | One activated generation. A panel action or provider request starts work in this generation. |
| Job and resource | An operation produces ordered events and one terminal outcome. A stream, file, process or buffer can outlive a callback within its owning session. |
| Native reference | A typed identity for an object in a particular helper. A memory view adds a byte length, offset, permitted access and a lifetime tied to its owner. |

## Success Criteria

- **SC-01.** Record the Studio build identity before and after each independent package installation and update. Zero changes to Studio, engine binaries, IDE extensions or Cloud catalog entries are needed to change provider behavior. Removing the relevant `.ada` file prevents that behavior.
- **SC-02.** The Model Notes and local-program scenarios pass on all three desktops. The live model demonstration produces a saved answer. The deterministic server verifies split responses, cancellation and reconnection. A binary file containing all 256 byte values survives download, storage and reload unchanged.
- **SC-03.** Run each transport and process scenario through the real tool host. Over ten start/cancel or reload cycles there are zero stale deliveries, leaked owned children, open listeners or partial published files. During a five-second stalled request a second editor action and cancellation both complete before the remote operation finishes.
- **SC-04.** On both signed hosts verify the native allocation scenario, missing or tampered dependencies, a hung call and a helper crash. Record zero native initializations during package inspection and zero double frees on normal cleanup.
- **SC-05.** Retain [the desktop dictation acceptance criteria](../086-desktop-tinyasr/spec.md#success-criteria), including ten warm recordings per language on each host, at least nine meeting the preview and two-second finalization goal, and zero automated sends, retained recordings or speech network requests. Separate live microphone, fixture and unsupported-platform evidence.
- **SC-06.** Every denial case records zero corresponding side effects. Existing tool, gallery, animation, speech, gameplay exclusion and mobile contracts retain their behavior. The four authoring workflows are discoverable from both skill distributions and their examples pass the intended host checks.
- **SC-07.** Check one valid call and one invalid signature in each API family through project checking and Studio language tooling. The valid call is offered with its required permission and available hosts. The invalid call is diagnosed before execution. An unavailable target identifies the missing capability and never falls back to another process or service.

## Assumptions

| Capability | Windows x64 and Linux x64 | macOS desktop | Other hosts |
| --- | --- | --- | --- |
| Source plugins, files, JSON, HTTP, sockets, developer-selected programs | Supported | Supported subject to OS permissions | No new access |
| Signed bundled executables, C/C++ libraries and migrated TinyASR | Supported | Explicitly unavailable in this version | No new access |

The local model and installed tools are developer-provided. A machine without a service can run the deterministic example server. A fixture result cannot establish actual inference. Game exports, new game-side dynamic loading, mobile or web extensions, clipboard changes, input automation and arbitrary address access are outside this version. Existing iPad speech remains separate. No publishing or production signing is implied.

## AdaEngine Design

### Existing contracts and ownership

[Godot comparison and local evidence](godot.md) cover each requested API family. The useful precedent is an independent add-on that can bring its own library. In Studio a plugin can also run without a panel. Giving a manifest another provider-specific switch would keep the current coupling.

- Keep [ADR-0023](../../Documentation/ArchitectureDecisions/0023-studio-tools-ui-panels.md) for panel resources, ordered callbacks, consent, document history and retirement. Extend its registration model with panel-free services and host jobs. Preserve the [approved network rules](../../Documentation/Designs/studio-plugin-network.md) and [generator boundary](../../Documentation/ArchitectureDecisions/0026-scripted-asset-generation-and-autonomous-studio.md).
- `AdaScriptCompilerCore` owns static declarations and context-aware type information. The language service and Studio consume the same signatures. `AdaScripting` owns the restricted tool context, bounded value conversion, staging and callback lifetime. Studio Tools owns grants, pickers, storage, transport, child supervision, package verification and dispatch. The engine has no dependency on the editor executable.
- Keep provider-specific behavior in third-party packages. `AdaAudio` continues to provide the speech interface. The composer owns user gestures, capture, draft revision, insertion and Undo. Only the helper loads a plugin library. The [game extension proposal](../077-native-runtime-extensions/spec.md) grants no editor privileges.
- The [VM registers optional classes](../../Sources/gravity-lang/src/runtime/gravity_vm.c). The [current restricted setup](../../Sources/AdaScripting/AdaScriptCommunityPolicy.swift) explicitly hides `System` but does not show equivalent removal of `File` or `ENV`. Source inspection indicates a discrepancy with the documented restriction. Check it in the real host. Enforce the tool boundary in the actual VM before any plugin code runs, including imports and read-only handlers. Do not rely on autocomplete or source spelling to enforce it. Leave unrelated game APIs alone.
- Record the accepted service and trust boundary in a new ADR linked from the Studio Tools documentation. Preserve historical decisions. The new speech package contract revises the scriptless part of [086](../086-desktop-tinyasr/spec.md) for new releases. [088](../088-ipad-tinyasr/spec.md) is unchanged.

### Package and lifecycle

A source plugin uses `Tools/<id>/plugin.json` with manifest version 3 and `Sources/` containing one `@tool(api: 5, …)` entry, helpers and optional `.ui` resources. Keep the existing source ZIP installer. Reject executable payloads on this route. A developer can grant access to an already installed program through a named local slot.

A signed extension uses the existing signed ZIP installer with protocol 5. Its signed manifest covers the AdaScript entry, permissions, service or panel contribution, resources, per-target executable and library declarations, signatures of callable functions, dependency inventory and file digests. Both routes use the same tool context. The manifest narrows each declared permission. Reject mismatches, unsupported combinations, conflicting identities and undeclared files before activation. Preserve the existing source and signed archive limits and validation. A developer can build and sign an ordinary native package independently and present its fingerprint for explicit publisher trust. Speech has additional rules below.

Keep tool APIs 1–4 and signed animation protocol 4 working. Older Studio versions should reject the new versions clearly. Keep a working release available until replacement validation succeeds. Install and review are separate from activation. A changed privileged script, payload, program or expanded grant requires fresh review. Revoking a grant immediately retires the relevant generation and invalidates pending requests. No script can approve its own access.

Short synchronous callbacks keep the current execution budgets. Activation registers panels or providers. Only active actions, service requests and their event callbacks can submit jobs. Submission returns an opaque ticket. Start work after the callback succeeds and after rechecking authorization. Dispatch ordered progress, data and completion through `onSystemEvent(editor, event)` on the originating instance. Keep the VM lock free during I/O. Use bounded queues, backpressure, deadlines and per-session quotas. A live consumer sees one terminal outcome. Retired sessions receive no further callbacks. Do not promise to undo an already sent request or completed external side effect.

### Proposed author surface

These names describe a proposed editor context, not callable APIs in today's build. Job results carry a ticket, operation, status, typed payload or stable error code and a display-safe message. Detached data excludes VM and editor objects. Handle values are unforgeable session references and cannot be serialized or reconstructed from JSON.

| AdaScript surface | Required behavior |
| --- | --- |
| `editor.system` | Read OS, architecture, tool API version and supported operations. Availability does not imply consent. Cancel a job by its ticket. |
| `editor.files` | List a folder with pagination, inspect metadata, create directories, read and write UTF-8 or bytes, read ranges, copy, move, explicitly replace or remove files and empty folders. Stream large content and commit a verified download. |
| `editor.json` and `editor.bytes` | Parse and encode data with a separate success flag and error location. Support objects, lists, strings, finite numbers, booleans and null. Preserve signed 64-bit integers or reject unrepresentable values. Provide bounded slicing, UTF-8 conversion and fixed-width numeric access with explicit endianness. |
| `editor.network` | GET and POST JSON, bounded text or bytes, response status and approved headers, incremental response bytes, downloads with progress, pause, resume and cancel. A script handles its own provider framing and data fields. |
| `editor.sockets` | Connect and exchange TCP bytes, UDP datagrams or WebSocket text and binary messages. Offer verified TLS for TCP and secure WebSockets. Allow explicitly granted loopback TCP listen/accept and UDP bind. Close or cancel by owned reference. |
| `editor.process` | `run` collects a bounded result. `spawn` gives a managed program with writable stdin, separate stdout and stderr, close-input, running, exit and stop operations. Distinguish launch failure from an exit code. |
| `editor.native` | Open a declared module, call a declared function by name and typed signature, read or write a checked view and release owned memory. Expose null, length, access and lifetime errors. |
| `editor.speech` | Register a provider, its language list and supported audio format. Receive a user-started, bounded audio session. Deliver replaceable previews, one final text, cancellation or failure. |

For example, the model panel can start a request from a normal action. A separate panel action cancels the returned ticket. The plugin assembles newline-delimited records across arbitrary byte chunks. It saves only after a completed response and a user action.

```ada
func generate(editor) {
    var body = ["model": model, "prompt": prompt, "stream": true];
    pending = editor.network.streamJSON("local-model", body, null);
}

func cancel(editor) {
    editor.system.cancel(pending);
}
```

Here `local-model` resolves to the reviewed POST endpoint in the manifest. The sample uses the [local generation protocol](https://docs.ollama.com/api/generate) and [streamed JSON records](https://docs.ollama.com/api/streaming). URL construction, request fields and response handling belong to the plugin. A second example exercises ordinary HTTPS with an origin-bound credential reference without shipping a secret.

### What the developer approves

- **Files.** Distinguish read-only package resources, private per-project plugin data, declared workspace subtrees and explicitly selected external files or folders. Bind read, write and destructive operations separately. Show concrete local paths to the user. Scripts use root references and relative names. Reject traversal, ambiguous platform paths, links, junctions and swaps that could leave the grant, including during creation or replacement. Never overwrite dirty editor documents behind the user's back. Preserve previous content on failed writes and interrupted downloads.
- **Network.** Authorize each destination, port, path, method and operation before sending, including redirects and resumes. Retain HTTPS validation and credential stripping. Permit local HTTP or WS only for a separately declared literal loopback address and port. Model Notes uses `POST http://127.0.0.1:11434/api/generate`. No implicit access to the rest of localhost or the LAN. Raw socket rules specify protocol, peer, port and direction. Validate resolved addresses at connection time. Never use a raw socket to attach host credentials. Withhold secrets, signed queries, full local paths, speech and request bodies from diagnostics.
- **Programs.** Present a signed package executable or a user-selected local executable, including its identity and argument policy. Never resolve a script-supplied program from PATH. Verify the approved identity again at launch. Use an argument array, explicit working directory, minimal environment and declared input constraints. No implicit shell, detached mode, unrelated process control or command string evaluation. Drain both output streams concurrently. Stop the supervised tree on cancellation, deadline, revoke and shutdown.
- **Trust.** A process or native library runs with the user's OS rights. It can access resources beyond the script grant. Make this explicit before enabling it. An isolated helper protects Studio's process from ordinary library failures and provides a place to terminate a hung call. It does not sandbox a malicious native program. File and network consent alone never authorizes code execution.

### Native memory and C++

A signed package can supply a C library implementing the versioned entry table or a small adapter exposing a C interface for an existing C++ library. It declares callable IDs, fixed-width values, strings, pointer types, nullability, ownership, length source, mutability, release operation and private dependencies. The helper loads verified per-target files using restricted dependency resolution. Validate interface version and the declared callable table before dispatch. C++ objects, exceptions, allocator details and library-specific layout stay inside the adapter. No arbitrary symbol lookup or direct calls into C++ class layouts.

A pointer returned to AdaScript is a reference to the original pointer in that helper. A pointer with unknown extent can be passed back only to a compatible function. Dereferencing requires a byte length supplied by the binding. Views may narrow a range or remove write access. They cannot extend it. Check offset, width, overflow and lifetime before each access. Serialize conflicting calls, reads and releases. Keep the owner alive through a call. Borrowed views cannot free their owner.

| User operation in a completed job callback | Observable outcome |
| --- | --- |
| `editor.native.call("clip", "allocate", [8])` | The completion returns an owned eight-byte buffer named `buffer` here. |
| `editor.native.write(buffer, 4, bytes)` | Four bytes replace the final four bytes of that allocation. |
| `editor.native.read(buffer, 4, 4)` | The result contains the four bytes in order, including any zero byte. |
| `editor.native.call("clip", "verify", [buffer])` | The verifier sees the original pointer with the edited data. |
| `editor.native.release(buffer)` | The library's matching destructor runs once and all views expire. |

Release remaining owners before normal unload, in dependency order. A helper crash invalidates the session's references immediately. The OS reclaims process memory in this case and destructor execution is not guaranteed. A new helper cannot revive old references. Raw numeric addresses, unbounded arithmetic, variadic calls and arbitrary callbacks into the VM are outside this version.

### TinyASR migration

The independent `AdaEngine/TinyASR-Plugin` repository owns `TinyASR.ada`, the provider manifest, packaged assets, worker, protocol mapping and build scripts. Keep the existing Rust inference code if appropriate. Python can build or test the ZIP. End users need neither language toolchain. The script starts the worker, handles readiness, streams approved samples, reduces partial and committed words, requests finalization and cancels. A token entry point forwarding everything to a TinyASR-specific Swift service fails acceptance.

Preserve [the installed worker's framing and limits](../086-desktop-tinyasr/contracts/worker.md) in the migrated adapter. Offer generic audio format conversion and byte framing where needed. Studio keeps per-take capture, speech-session validation, cancellation, Undo and draft insertion. Restrict voice delivery to a reviewed speech publisher and a specific release with explicit project consent. A self-signed plugin cannot request microphone samples by claiming to be a speech provider. Speech sessions expose only the current audio stream and declared worker, with no script-level network, external files, local executable slots or general editor access. Keep audio and tentative text in memory. Users start recording and submit text themselves.

Use provider metadata for languages and display name. If no provider is active, offer the signed ZIP installer and Studio Tools. Selecting a different provider is an explicit action. Do not select one by discovery order. Keep the existing verified protocol 4 speech path solely for compatibility with installed releases, without widening its publisher or payload rules. Installing protocol 5 requires fresh consent. New providers must work with that legacy path disabled. No new provider-specific source, file names, URLs or model choices belong in desktop Studio.

### Studio interaction and visual proposal

Use the existing permission dialog, Studio Tools settings, signed-package review, composer and `.ui` controls. Follow `Theme.adaEditor`, Open Sans, the bundled Material Symbols and `EditorStudioPluginButtonStyle`. Keep the signature and full publisher fingerprint in install review. Show the effective grant and selected program before enabling. Disable approval until required selections are valid. Keep denial easy, scroll long lists, wrap long paths, restore focus on Escape and show the reason for a suspended grant. Use explicit error text and a keyboard path in English and Russian. TinyASR remains a service in both existing chat surfaces. The Model Notes example is a plugin-owned panel.

![Folder and executable review, active and suspended grants](access-review.png)

![Speech consent, provider discovery, recording and model panel states](plugin-states.png)

The proposed screenshots are mockups. Names, example versions and paths illustrate the states. Keep the remaining recording states from [the desktop dictation reference](../086-desktop-tinyasr/dictation-v1.png). Verify normal and narrow layouts, text scaling, hover, pressed, focus, disabled, busy, cancellation, save, retry and revocation on the affected native hosts.

| Reviewed asset | SHA-256 |
| --- | --- |
| `access-review.png` | `c1a58b6d4ae986e871aede86d67a5e1881c39efb697e6a8e91def54dafb3f968` |
| `plugin-states.png` | `d53f6b4ac8bdefe2ef033820af432a90ac22ad2a1dc9f0a1d77e3512cdf8b29e` |

### Author guidance and verification

Author the Ada Skills in `AdaAgentPlugin/plugins/ada-studio/skills/` and sync the corresponding directories to `Editor/Sources/AdaEditor/Assets/AgentSkills/`. Keep the contributor workflow in `.agents/skills/` separate. Each entry names a real example, explains which files belong to the plugin, shows how to verify it and reports unavailable APIs honestly.

| Skill | Question it answers |
| --- | --- |
| `ada-plugin-authoring` | Is this a game library, an engine plugin, a Studio tool, an AI action or a signed extension? Explain runtime boundaries and choose a package. |
| `ada-studio-panels` | How do I build a standalone `.ada` and `.ui` panel, place it, bind actions and test reload and Undo? |
| `ada-studio-system-plugins` | How do I request files, processes and network access, parse JSON and cancel work in an ordinary plugin? |
| `ada-studio-native-extensions` | How do I ship a service, signed worker or C++ adapter with a typed pointer contract and verify cleanup, compatibility and update? |

Publish a plugin-author walkthrough in `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSystemPlugins.md`. Update `StudioTools.md` and `StudioAgentInterface.md` in the same directory. Link the article from `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, `StudioGuide.md` and the offline guide map in `Documentation/DocCTheme/guides.json`. Include prerequisites, activation, refusal, cancellation, support matrix, privacy, compatibility and troubleshooting. Keep author examples in `Editor/Documentation/Examples/StudioTools/` and link to the independent TinyASR source. Verify from a clean sample project using actual ZIPs. Do not hand-edit the generated catalog.

Check skill metadata, synchronization, Studio discovery through `editor.skills.list/read` and installed CLI `skill list` and `skill show`. Build the affected DocC catalog, run `python scripts/check-docc-guides.py`, regenerate offline documentation with `python Editor/scripts/update-offline-documentation.py` and run its `--check` mode. Review actual rendered states and integration results separately from static checks. Record unavailable host or live-model evidence as blocked.
