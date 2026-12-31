# Verification guide

Build and stage the editor via `python ada_tool.py build studio` on each supported desktop. Use the package instructions in [AdaEngine/TinyASR-Plugin](https://github.com/AdaEngine/TinyASR-Plugin). Check a mismatched host, tampered update and missing consent first. Install the matching release and grant it access for a disposable project.

Offline, attach a file and type “Add a bridge.” Select English and dictate “Put lights on both sides”. Confirm previews, Done, Undo, cancellation, failure recovery and one deliberate submission after reconnecting. Repeat in the sidebar and Agent interface with a second session open. Test Russian and Ukrainian and measure the full recording matrix in the design. Compare against the rendered proposal at narrow and normal widths. Verify no worker or recording survives cancellation. Check exported game contents and the existing animation tool.

Run the standalone session example without the editor and verify both terminal outcomes. Run the DocC guide checker and regenerate and verify offline documentation.

## Local verification

2026-12-30 on AMD Ryzen 9 7900X, Windows NT 10.0.26300 x64 with Swift 6.3.1, and Ubuntu 24.04 WSL2 x64 with Swift 6.3.2. The worker tests used generated PCM through framed pipes. No microphone, desktop audio backend or user speech was used.

Both 1.0.0 ZIPs have an Ed25519 signature from the same local development key. Use the [preview release](https://github.com/AdaEngine/TinyASR-Plugin/releases/tag/v1.0.0) and install the matching ZIP from a file. The signed SHA-256 manifest covers the executable, language pack, Silero VAD and notices. Artifact hashes follow.

| Target | ZIP SHA-256 |
| --- | --- |
| windows-x64 | `3386f87e2d54b79a18ee27e3182c6f86d384a5489d77f84f09bcf9b0116be6e6` |
| linux-x64 | `ce8b5f8708a2093c3f022cbfc4ac22b2e5d4eb696e9c18d92bc3e8c3eaa9a10b` |

### Worker timing

Each cell uses one first run followed by ten independent process starts replaying the same synthetic bridge prompt as fast as the worker accepts it. The first number measures the initial launch to ready. The second measures the worst final request to process exit in the next ten runs. All 60 repeated takes below produced a nonempty provisional result. This exercise excludes UI latency, realtime device input and human accuracy evaluation.

| Fixture | Windows first / worst finish | Linux first / worst finish | Text observations |
| --- | --- | --- | --- |
| English, Zira, 5.59 s | 125 / 94 ms | 167 / 123 ms | Matched both sentences. |
| Russian, Piper Irina, 7.29 s | 312 / 204 ms | 224 / 252 ms | “Поставь” became “Постав” on both. |
| Ukrainian, Piper, 5.69 s | 266 / 266 ms | 280 / 350 ms | Matched both sentences after lowercasing the input for the synthesizer. |

The initial Ukrainian synthesizer skipped two uppercase letters and that fixture yielded errors. Additional eSpeak NG robotic voices frequently produced empty or inaccurate text in Russian and Ukrainian. The tests do not establish recognition quality for natural or varied pronunciation. No spelling or phonetic rewrites were added.

### Checks and remaining work

- Windows built AdaEditor and its test bundle. All 24 selected voice, file-drop and extension tests passed with both animation fixtures supplied, including real worker cancellation and the signed panel test. All 25 existing chat UI tests passed. Headless checks covered both composer locations at 360 and 800 points. See `.build-tools/voice-086/revision.log`, `test-all.log` and `chat-test.log`. Swift emitted progress decoding warnings. An earlier SwiftPM test discovery hung, so tests were executed through the built Swift Testing bundle.
- Nine focused Swift Testing tests exercised capture buffering and the speech API. Four Python tests covered the archive producer. The runner recorded Red, Green and Refactor for archive validation and Studio acceptance. The other slices have focused passing checks without a complete runner-recorded Red cycle.
- Linux ran the native worker and Swift adapter with the real capture types and speech session in a small standalone AdaAudio module. The isolated test exported these through a minimal AdaEngine facade. The DocC example also ran. The full Linux editor was not built or staged.
- DocC converted the AdaEngine catalog under WSL using a cached AdaEngine symbol graph, with existing unrelated documentation warnings. The two updated articles were present. The guide checker verified 94 classifications, 87 topics and 31 Studio IDs. The offline snapshot check verified 74 guides.
- Outstanding checks include live desktop recordings, device denial and loss, rendered localized states, keyboard navigation, network traffic and exported game inspection, the full platform and dependency review, and production readiness. The results above predate extraction to a clean PR branch. The standalone worker source and packager are in AdaEngine/TinyASR-Plugin.
