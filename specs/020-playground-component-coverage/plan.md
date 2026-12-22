# Implementation Plan: Playground component coverage

**Spec**: [spec.md](spec.md) (approved by the human in chat on 2026-12-09, reviewed SHA-256 `64b34af5…2926`) · **Date**: 2026-12-09

Scope of this change: slices 1 and 2 of the spec. Slice 3 (2D lights, camera follow) and slice 4 are separate changes.

## Technical context

- Swift 6.2 language mode. Player is `Tools/AdaWebPlayer` (WASI executable, no host unit tests); validation that does not
  need a renderer lives in `Sources/AdaScriptCompilerCore` and is tested in `Tests/AdaScriptCompilerCoreTests`
  (the `AdaWebPlayerMesh2D` pattern).
- Wasm builds run in the Ubuntu WSL worker (`python ada_tool.py build wasm`); browser goldens run with
  `script/web_golden_saga.mjs`.
- Checkout carries unrelated uncommitted work in the main checkout; this worktree starts from `3edc4cf6` and is clean.

## Design decisions

- **One validated payload type per component**, in `AdaScriptCompilerCore`: `AdaWebPlayerSpotLight`,
  `AdaWebPlayerModelAnimationPlayback`, `AdaWebPlayerPhysicsBody3D`. Each takes the `StudioValue`-free JSON values
  (numbers/strings) the Player reads and throws `AdaWebPlayerProjectError.invalid(...)`. The Player only builds the
  engine component from the validated value, so Red tests do not need a renderer.
- **3D physics plugin is conditional.** `PlayerSceneComponents.prepare` already visits every component; the Player
  derives `usesPhysics3D` from the scene document (any entity with `AdaPhysics.PhysicsBody3DComponent`) and installs
  `Physics3DPlugin(gravity:subStepCount:)` only when `!PlayerBrowserSession.editMode && usesPhysics3D`.
  Gravity and sub-steps come from `runtime.plugins.settings.physics3d` of `runtime-settings.json` (or
  `.ada/project.json`), defaulting to `[0, -9.81, 0]` and 2, via `PlayerAdaProjectSettings`.
- **Editor mode registers but does not simulate**, as Physics 2D: the components still decode (so the scene validates
  and bounds picking works) and `Physics3DPlugin` is absent.
- **Publication order.** `StudioRuntimeCapabilities.components` gains `SpotLightComponent` and
  `ModelAnimationPlayback3DComponent` once slice 1 decodes pass; `PhysicsBody3DComponent` only after the spike passes.
  Wire keys are the native `String(reflecting:)` names (`AdaScene.SpotLightComponent`,
  `AdaScene.ModelAnimationPlayback3DComponent`, `AdaPhysics.PhysicsBody3DComponent`).
- **Browser field lists** (`EditorAgentWebContract.browserFields`):
  SpotLight `radiance, intensity, range, castShadows, innerConeAngle, outerConeAngle`;
  ModelAnimationPlayback `clip, speed, repeats, isPlaying, transitionDuration`;
  PhysicsBody3D `mode, isTrigger, gravityScale, linearVelocity, angularVelocity, material, massProperties, shapes`.
  Shadow bias, shadow priority and indirect intensity stay native-only and are reported in `ignoredNativeFields`.
- **Spike first for physics.** A throwaway fixture `Tests/WebGolden/SAGAPhysics3D` (floor + cube) is built into the wasm
  player before any publication change; its result is recorded in the spec.

## Structure

| Path | Responsibility |
| --- | --- |
| `Sources/AdaScriptCompilerCore/AdaWebPlayerSpotLight.swift` | spot light payload validation |
| `Sources/AdaScriptCompilerCore/AdaWebPlayerModelAnimationPlayback.swift` | playback payload validation |
| `Sources/AdaScriptCompilerCore/AdaWebPlayerPhysicsBody3D.swift` | body/material/mass/shapes validation |
| `Tools/AdaWebPlayer/PlayerSceneComponents.swift` | three decode cases |
| `Tools/AdaWebPlayer/PlayerScene.swift` | conditional `Physics3DPlugin`, project physics settings |
| `Tools/AdaWebPlayer/PlayerAgentBridge.swift` | native payload checks for new types |
| `Editor/StudioCore/Sources/AdaStudioCore/StudioScene.swift` | capability set |
| `Editor/Sources/AdaEditor/Agent/EditorAgentWebContract.swift` | `browserFields` |
| `Editor/WebUI/assets/agent-contract.json` | regenerated contract |
| `Editor/WebUI/src/ui/inspector.jsx`, `authoring-validation.js`, localization | names, native checks, en/ru |
| `Tests/WebGolden/SAGAPhysics3D`, `SAGAComponents`, `script/web_golden_saga.mjs` | browser evidence |
| `Editor/Documentation/StudioWeb.md` | user article |

## Verification

- Host: `swift test --filter AdaWebPlayer…Tests` (new suites), StudioCore and AdaEditor contract tests, WebUI
  `node --test "test/*.test.mjs"`, `export-web-agent-contract.py --check`.
- Browser (blocked if the wasm build or WebGPU Chromium is unavailable): the two fixtures.
- Independent review in a separate context before closing.

## User documentation

New section "Components in the browser Player" in `Editor/Documentation/StudioWeb.md` (article and navigation source).

## Spike result (T004)

Run on 2026-12-09 on Windows with Chrome (WebGPU) against a wasm Player built from this branch:
`node script/web_golden_saga.mjs <SAGAPhysics3D bundle> --physics3d`. The red dynamic cube that starts at y = 6 fell and
came to rest on the green floor (cube rows 111–138 above the floor top at 125; stable over the capture). Box3D therefore steps
in the browser with one worker, and `AdaPhysics.PhysicsBody3DComponent` is published. `--components` loads one scene with
every asset-free published component, including a 3D body, and shows the red spot light cone.
