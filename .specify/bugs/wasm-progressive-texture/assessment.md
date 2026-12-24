# Progressive texture import on WASI

- **Result**: in-contract

## Reproduction
Export AdaWebPlayer with the Swift 6.3.2 WASM SDK and an isolated SwiftPM scratch directory. Compilation fails in ProgressiveTexture.initial() at the atomic write. The full log is in .build-tools/playground-linux-2.log.

## Suspected Code Paths
Sources/AdaRender/Texture/ProgressiveTexture.swift is compiled into AdaRender for both browser and native targets.

## Root Cause Hypothesis
Foundation on WASI does not provide atomic writes via temporary files. Even an unreachable cache miss branch must compile.

## Proposed Remediation
Use the existing original texture path in the browser. Preserve native disk caching and atomic writes. Rebuild the actual player and exercise a bundled project in Chrome.

## Risks & Considerations
Avoid partial cache files and preserve native mip loading. No change to the project format or editor UI is required.

## Open Questions
None.
