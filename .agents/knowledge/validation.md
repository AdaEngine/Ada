# Validation and Evidence

Use `python script/check_contribution.py plan` to inspect selected checks and `run`/`check` to
execute them. See [Review preflight and log diagnostics](../../Documentation/ContributorValidation.md#review-preflight-and-log-diagnostics)
for missing prerequisites and compact previews, [workflow commands](workflow.md), and the existing
[target/build reference](../skills/adaengine-development/references/validation.md).

Profiles in `.agents/validation.json` select common, Python, root Swift, Editor, WebUI, GPU, platform,
documentation, and workflow checks. Changed manifests/shared code broaden the required profile.
Do not label a missing tool, empty suite, disabled backend, or unsupported host as inapplicable.

| Result | Interpretation |
| --- | --- |
| passed | The real command ran and the expected outcome was established |
| failed | A problem was detected; inspect the linked log |
| blocked | A required prerequisite or evidence is missing |
| not_applicable | The profile explains why the category is irrelevant; reviewer checks the reason |
| deferred | Publication only: an unavailable local check is assigned to a mandatory CI job; never a completion success |

Install pinned Python tools explicitly with `python -m pip install -r script/contribution-requirements.txt`,
inside a Python 3.11+ venv. The interpreter running the full profile must see those tools.
The runner itself supports Python 3.9 and uses the standard library; it never silently installs analyzers.
Older Python runtimes cannot resolve the fixed versions of several analyzer dependencies. Keep their
core compatibility test separate from the full analyzer environment; do not ignore dependency advisories.

A Python suite that needs a particular host, environment variable, command, Python module or built tool declares
it in `python_suite_requirements` (`platforms`, `environment`, `commands` on PATH, importable `modules`, built
`executables`). A nested list in `commands` means any one of its names. Without the prerequisite the suite is blocked,
or deferred in publication through the `pre_push.ci_checks` entry named by the suite path. That job must
provide the prerequisite and run the suite with `check`, and the contributor gate must require it.
When only some test classes need it, name them in `tests`: the rest of the suite still runs locally.
A job that owns suites may use `check --suites-only`, which runs the selected Python suites and no other check;
use it when a complete check over their paths needs something that job cannot provide.
Name a command `validate_*.py` rather than `test_*.py` when it defines no unittest tests.

Ruff checks Python lint; Bandit performs Python AST security analysis. Secret detection is offline
and redacts values. Dependency auditing may contact advisory/package services and is not a secret upload.
Each analyzer has limits; no tool proves arbitrary code correct or detects every credential.

SwiftLint lint and analyze are separate. The runner scopes project rules to affected owned Swift files,
including Editor/Tests/Plugins where relevant; it does not inherit a misleading Sources-only coverage claim.
Analyze requires a current compiler log containing the affected compilation commands. An incremental
build without those commands may require a new task-owned scratch path on a supported host.

Focused tests precede owning/downstream suites. UI, asset, rendering, browser, and service changes may
also require a real runtime command. Provide meaningful JSON argv recipes when the default adapter
cannot establish behavior; the reviewer checks that they exercise the relevant production path.
Platform/advisory adapters without a supported recipe remain blocked rather than silently passing.

Reports and logs are ignored local evidence. They include source fingerprints and tool identities;
edits invalidate earlier results. Preserve Red failure logs and Green results. A final green run does
not prove TDD ordering, and a self-authored review report does not establish reviewer independence.
Do not run the engine's full build for documentation/tooling-only work unless its production behavior changes.

## Build, lint, and test commands

### Unified developer CLI
- Use `python ada_tool.py` from the repository root (Python 3.9+, standard library only;
  `python3` on hosts where that is the Python command). Guide: [Documentation/Tooling.md](../../Documentation/Tooling.md).
- `python ada_tool.py doctor` reports missing tools and fixes without installing/downloading.
  Use `--profile studio|wasm|playground` to narrow checks and `--json` for automation;
  exit code 1 means a required dependency is missing.
- `python ada_tool.py prepare` installs system prerequisites, pinned Swift, native
  Studio dependencies, the WASM SDK and Node/pnpm frontend dependencies. Select components
  with `prepare studio`, `prepare swift`, `prepare wasm` or `prepare playground`.
  `--skip-system` skips apt/brew/winget prerequisites; it does not skip toolchain downloads.
  Windows WASM uses the existing Ubuntu 24.04 WSL worker; WSL must already be enabled.
- `python ada_tool.py install studio` builds and installs Release Standalone;
  `--debug` installs Debug alongside Release with a separate folder/shortcut.
  `--source PATH` installs a complete extracted distribution or macOS `.app` without compiling;
  `--destination PATH` names the exact application folder, including `.app` on macOS.
  `--launch` opens it after installation. Defaults are per-user, including `~/Applications` on macOS.
- `python ada_tool.py build studio|engine` builds without installing; `--debug`, `--jobs N`,
  `--scratch-path PATH` and `--swift PATH` select the build configuration/tools.
  `python ada_tool.py run studio [--debug|--profile]` opens an installed distribution.
  `--profile` (build/install/run) is release plus debug symbols in a separate cache and
  installation, for CPU profilers (WPA/Superluminal on Windows, Instruments, perf).
- `python ada_tool.py build playground --cloud-panels PATH` builds the existing DOM shell;
  the panels must first be built in adawebsite with `npm run build:panels`.
  `python ada_tool.py build wasm --output dist/web` exports DOM Studio and AdaWebPlayer,
  using WSL on Windows. `--ui-dist PATH` reuses a built frontend.
  `python ada_tool.py serve playground|wasm` provides a loopback static preview, without Cloud services.
- Mutating commands support `--dry-run`; no installers, downloads or builds run in that mode.
  Host-specific state and default scratch directories live under `.build-tools/ada-tool/<os>-<arch>/`;
  compiler logs are there too. Do not delete the user's shared `.build`.
- Version policy lives in [Tools/ada-toolchain.json](../../Tools/ada-toolchain.json): Windows native
  Swift 6.3.1, macOS/Linux and WASM Swift 6.3.2; the engine language mode remains Swift 6.2.
  Lore retains its existing pin. The CLI reads the pnpm pin from `Editor/WebUI/package.json`.
  Windows requires MSVC 14.44+ (VS 2022 17.14+); `doctor` rejects older toolsets
  before a build, and `prepare studio` upgrades existing VS 2022 Build Tools when necessary.
- Keep implementation in `script/ada_tools/`. Test with `python script/test_ada_tool.py`.
  Existing platform installers/packagers, bootstrap helpers, GPU validators and their tests
  remain used by CLI/CI/plugins/release distributions. Do not delete them as temporary task scripts
  without checking their callers and migrating those callers.

### Build
- SwiftPM build: `swift build`
- Build docs: see Documentation section below.

#### Swift Toolchain Cache Compatibility
- The shared `.build` directory may contain modules produced by a different Swift toolchain. If the first build or test reports that a module was compiled with another Swift version and cannot be imported, treat it as a stale-cache/toolchain mismatch rather than a source failure.
- Do not delete or rewrite the user's shared `.build` directory. Immediately retry with an isolated scratch directory, for example: `swift test --scratch-path /tmp/adaengine-swift-build --filter SomeSuiteName` or `swift build --scratch-path /tmp/adaengine-swift-build`.
- Reuse the same scratch path for subsequent commands in the task so the clean build remains incremental.

### GPU validation (SAGA)
- Native desktop rendering goes through SAGA (Vulkan on Windows and Linux, Metal on Apple); browsers use SAGA's
  WebGPU host. Swan, Dawn, Tint and the DLSS bridge are removed and are not coming back.
- For shader, sprite-renderer or GPU changes, run `script/validate_gpu.sh` from the engine root with Swift 6.3.2.
  It compiles fresh WESL shaders through SAGACompiler, runs the sprite smokes and the 3D GPU suites
  (`Render3DGPUTests`) on SAGA native against `Tests/AdaEngineTests/GoldenFrames/saga-metal` on macOS or
  `Tests/AdaEngineTests/GoldenFrames/saga` on Vulkan. It also checks agreement across the reference sets.
  It runs its package sequentially because the engine owns one process-wide renderer.
- Native Vulkan builds resolve the pinned SAGA Vulkan revision through SwiftPM. Set `ADAENGINE_SAGA_PACKAGE_PATH` to develop against another checkout.
  Native headless builds (`ADAENGINE_HEADLESS=1`) resolve the pinned SAGA CPU shader compiler through SwiftPM and run without a graphics device.

### Test
- **Use Swift Testing** for AdaEngine package tests: `import Testing`, `@Suite`, `@Test`, and `#expect` / `#require`. Do not add new **XCTest**-based tests in `AdaEngine/Tests/`.
- 3D rendering is checked with golden frames. The GPU suites are gated by
  `ADAENGINE_GOLDEN_SAGA=1` (through `script/validate_gpu.sh`). References live in
  `Tests/AdaEngineTests/GoldenFrames/<backend>`; re-record with `ADAENGINE_GOLDEN_RECORD=1`
  and review the diff images written to `ADAENGINE_GOLDEN_OUTPUT` on a mismatch. Keep every
  GPU suite nested under `Render3DGPUTests`, which serializes them.
- Measure 3D performance with the benchmark, never by eye: `ADAENGINE_PERF=1 ADAENGINE_GOLDEN_SAGA=1
  swift test -c release -Xswiftc -enable-testing --filter Render3DGPUTests/Benchmarks` (options and
  interpretation in ADR-0027, "Performance pass 1"). Run it on a quiet machine; other GPU work inflates results.
- Run all tests: `swift test --parallel`
- Run a single test target:
  - `swift test --parallel --filter AdaEngineTests`
- Run a single test (SwiftPM `--filter` matches symbol names; Swift Testing suites are often filterable by suite string):
  - `swift test --filter SomeSuiteName`
  - `swift test --filter AdaSpriteTests`

### Lint
- SwiftLint is wired as a SwiftPM build tool plugin for macOS/Linux.
- Run SwiftLint manually (if installed): `swiftlint --config .swiftlint.yml`
- AdaScript layout is checked by `AdaScriptLinter` in `AdaScriptCompilerCore` and
  published as `adascript-lint` workspace warnings. Fix these after script edits.
  Desktop projects can enforce them with
  `adastudio validate --project <directory> --lint strict --format json`
  (exit code 3 for style violations). Rules and modes:
  [Editor/Documentation/AdaScriptLint.md](../../Editor/Documentation/AdaScriptLint.md).

### Documentation
- Build docs (from CI workflow):
  - `swift package --allow-writing-to-directory ./docs \
    generate-documentation \
    --output-path ./docs \
    --transform-for-static-hosting \
    --hosting-base-path adaengine-docs \
    --enable-experimental-combined-documentation \
    --target AdaEngine --target AdaECS --target AdaScripting --target AdaRender --target AdaUI \
    --target AdaApp --target AdaPlatform --target AdaAssets --target AdaAudio \
    --target AdaTransform --target AdaText --target AdaInput --target AdaScene \
    --target AdaTilemap --target AdaPhysics --target AdaSprite --target AdaUtils \
    --target Math`

## Platform and Tooling Notes
- Recommended editor: Xcode 26.2 or VSCode with Swift extension.
